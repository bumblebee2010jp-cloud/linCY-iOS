// State-transition tests for JS/native handoff. No browser or iOS emulation.
const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const path = require('node:path');
class Element {
  constructor() { this.attributes = new Map(); this.isConnected = true; }
  setAttribute(key, value) { this.attributes.set(key, value); }
  removeAttribute(key) { this.attributes.delete(key); }
  hasAttribute(key) { return this.attributes.has(key); }
  append() {}
}
class Video extends Element {
  webkitEnterFullscreen() { this.entered = true; }
}
class Document {
  constructor() { this.events = []; this.listeners = {}; this.documentElement = new Element(); }
  dispatchEvent(event) { this.events.push(event.type); }
  addEventListener(name, callback) { this.listeners[name] = callback; }
  getElementById() { return null; }
  createElement() { return {}; }
  querySelectorAll() { return []; }
}
(async () => {
  const document = new Document(), messages = [], listeners = {};
  const window = {webkit:{messageHandlers:{mediaHost:{postMessage:body => messages.push(body)}}},
    dispatchEvent:() => {}, addEventListener:(name, fn) => { listeners[name] = fn; }};
  const context = {document, window, Document, Element, HTMLVideoElement:Video,
    navigator:{}, Event:class { constructor(type) { this.type = type; } },
    MutationObserver:class { observe() {} }, setTimeout, clearTimeout, console};
  vm.runInNewContext(fs.readFileSync(path.join(__dirname, '../linCY/MediaBridge.js'), 'utf8'), context);
  assert.equal(document.documentElement.hasAttribute('data-lincy-app-fullscreen'), false,
    'startup must not hide playback/selection toolbars');
  assert.equal(document.fullscreenElement, null);
  assert.equal(messages.length, 0, 'startup must not request playback fullscreen');
  const tile = new Element();
  const entering = tile.requestFullscreen();
  assert.equal(messages.at(-1).action, 'enter');
  assert.equal(document.fullscreenElement, tile);
  window.linCYNativeDidEnter(); await entering;
  assert.equal(document.documentElement.attributes.has('data-lincy-app-fullscreen'), true);
  await document.exitFullscreen();
  assert.equal(messages.at(-1).action, 'exit');
  window.linCYNativeDidExit();
  assert.equal(document.fullscreenElement, null);
  assert.equal(tile.attributes.has('data-lincy-fullscreen'), false);
  assert.equal(document.documentElement.attributes.has('data-lincy-app-fullscreen'), false);
  // Native toolbar enters with no Element.requestFullscreen() call. It must
  // still hide the server title and remove margins, then restore on exit.
  window.linCYNativeWillEnter();
  assert.equal(document.documentElement.attributes.has('data-lincy-app-fullscreen'), true);
  window.linCYNativeDidEnter();
  assert.equal(document.fullscreenElement, null);
  await document.exitFullscreen();
  assert.equal(messages.at(-1).action, 'exit');
  window.linCYNativeDidExit();
  assert.equal(document.documentElement.attributes.has('data-lincy-app-fullscreen'), false);
  const rejected = tile.requestFullscreen();
  const rejection = assert.rejects(rejected, /cancelled/);
  window.linCYNativeDenied(); await rejection;
  assert.equal(document.fullscreenElement, null);
  assert.equal(document.documentElement.attributes.has('data-lincy-app-fullscreen'), false);
  const nativeVideo = new Video(), count = messages.length;
  await nativeVideo.requestFullscreen();
  assert.equal(nativeVideo.entered, true);
  assert.equal(messages.length, count, 'single video must not enter the group container');
  await context.navigator.clipboard.writeText('http://server/media/1');
  assert.equal(messages.at(-1).action, 'copy');
  listeners.DOMContentLoaded();
  console.log('PASS: group and toolbar fullscreen page-state/restore, rejection cleanup, single-video system handoff, clipboard bridge');
})().catch(error => { console.error(error); process.exitCode = 1; });
