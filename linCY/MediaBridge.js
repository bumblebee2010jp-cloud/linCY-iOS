/* iOS host adaptation. Runs before server scripts; media algorithms remain original. */
(() => {
  'use strict';
  const send = body => window.webkit.messageHandlers.mediaHost.postMessage(body);
  const css = `html,body { margin:0!important;padding:0!important; }
    body > .container { width:100%!important;max-width:none!important;margin:0!important; }
    body > .container > header { display:none!important; }
    .main-nav,#view-stats,#view-admin { display:none!important; }
    html[data-lincy-app-fullscreen],html[data-lincy-app-fullscreen] body {
      margin:0!important;padding:0!important;background:#000!important; }
    html[data-lincy-app-fullscreen] body > .container {
      width:100%!important;max-width:none!important;margin:0!important;padding:0!important;gap:0!important; }
    html[data-lincy-app-fullscreen] body > .container > header,
    html[data-lincy-app-fullscreen] .private-library-banner { display:none!important; }
    html[data-lincy-app-fullscreen] .private-video-wall {
      inset:0!important;width:100%!important;height:100dvh!important;max-width:none!important;
      max-height:none!important;margin:0!important;padding:0!important;border:0!important;border-radius:0!important; }
    html[data-lincy-app-fullscreen] .private-video-wall > .private-wall-toolbar { display:none!important; }
    [data-lincy-fullscreen] {position:fixed!important;inset:0!important;width:100vw!important;
    height:100dvh!important;max-width:none!important;max-height:none!important;margin:0!important;
    z-index:2147483646!important;background:#000;box-sizing:border-box!important;}`;
  function style() {
    if (!document.documentElement || document.getElementById('lincy-host-style')) return;
    const node = document.createElement('style'); node.id = 'lincy-host-style'; node.textContent = css;
    document.documentElement.append(node);
  }
  let target = null;
  let pending = null;
  let timer = 0;
  const oldFullscreen = Object.getOwnPropertyDescriptor(Document.prototype, 'fullscreenElement');
  const oldWebkitFullscreen = Object.getOwnPropertyDescriptor(Document.prototype, 'webkitFullscreenElement');
  function changed() {
    document.dispatchEvent(new Event('fullscreenchange'));
    document.dispatchEvent(new Event('webkitfullscreenchange'));
    window.dispatchEvent(new Event('resize'));
  }
  for (const [name, old] of [['fullscreenElement', oldFullscreen], ['webkitFullscreenElement', oldWebkitFullscreen]]) {
    try { Object.defineProperty(document, name, {configurable:true, get:() => target || old?.get?.call(document) || null}); }
    catch (_) { /* Native host fullscreen remains available from its toolbar. */ }
  }
  function cleanup() {
    clearTimeout(timer);
    document.documentElement?.removeAttribute('data-lincy-app-fullscreen');
    target?.removeAttribute('data-lincy-fullscreen'); target = null;
    if (pending) { pending.reject(new Error('Fullscreen cancelled')); pending = null; }
    changed();
  }
  // Native toolbar entry has no JS fullscreen target. Track the native state
  // independently so both entry paths remove the server's page title/margins.
  window.linCYNativeWillEnter = () => {
    document.documentElement?.setAttribute('data-lincy-app-fullscreen', '');
  };
  window.linCYNativeDidEnter = () => {
    window.linCYNativeWillEnter();
    clearTimeout(timer);
    if (pending) { const wait = pending; pending = null; wait.resolve(); }
    changed();
  };
  window.linCYNativeDidExit = cleanup;
  window.linCYNativeDenied = () => cleanup();
  function requestFullscreen() {
    // A single HTML video uses WebKit's system video controller. Do not replace
    // it with a second AVPlayer: that would lose the authenticated stream/time.
    if (this instanceof HTMLVideoElement && typeof this.webkitEnterFullscreen === 'function') {
      try { this.webkitEnterFullscreen(); return Promise.resolve(); }
      catch (error) { return Promise.reject(error); }
    }
    if (target === this) return Promise.resolve();
    if (pending || target) return Promise.reject(new Error('Fullscreen already active'));
    target = this; target.setAttribute('data-lincy-fullscreen', '');
    return new Promise((resolve, reject) => {
      pending = {resolve, reject};
      timer = setTimeout(() => { if (pending) { send({action:'exit'}); cleanup(); } }, 5000);
      send({action:'enter'});
    });
  }
  Element.prototype.requestFullscreen = requestFullscreen;
  Element.prototype.webkitRequestFullscreen = requestFullscreen;
  const exit = function () {
    if (target || document.documentElement?.hasAttribute('data-lincy-app-fullscreen')) {
      send({action:'exit'}); return Promise.resolve();
    }
    const nativeVideo = [...document.querySelectorAll('video')].find(video => video.webkitDisplayingFullscreen);
    nativeVideo?.webkitExitFullscreen?.();
    return Promise.resolve();
  };
  document.exitFullscreen = exit;
  document.webkitExitFullscreen = exit;
  document.addEventListener('keydown', event => { if (event.key === 'Escape' && target) exit(); });
  new MutationObserver(() => {
    style();
    if (target && !target.isConnected) { send({action:'exit'}); cleanup(); }
  }).observe(document, {childList:true, subtree:true});
  style();
  window.addEventListener('DOMContentLoaded', () => {
    // Keep .main-nav as the private-library banner's insertion anchor.
    document.querySelectorAll('.main-nav > *,#view-stats,#view-admin').forEach(node => node.remove());
    window.switchToFileTransfer = () => {};
    const browseSwitch = window.switchNav;
    if (typeof browseSwitch === 'function') window.switchNav = nav => { if (nav === 'browse') browseSwitch(nav); };
  });
  // Web Share is unavailable in some WKWebView versions. Use the system share
  // sheet for the original media-save flow instead of silently losing Save.
  if (typeof navigator.share !== 'function') {
    try {
      Object.defineProperty(navigator, 'canShare', {configurable:true, value: value => value?.files?.length === 1});
      Object.defineProperty(navigator, 'share', {configurable:true, value: async value => {
        const file = value?.files?.[0];
        if (!file || value.files.length !== 1) throw new Error('请选择一个媒体文件');
        if (file.size > 128 * 1024 * 1024) throw new Error('请通过下载原文件保存较大媒体');
        const encoded = await new Promise((resolve, reject) => {
          const reader = new FileReader(); reader.onerror = () => reject(reader.error);
          reader.onload = () => resolve(String(reader.result).split(',')[1]); reader.readAsDataURL(file);
        });
        send({action:'share', name:file.name, data:encoded});
      }});
    } catch (_) { /* Original download action remains available. */ }
  }
  // LAN HTTP pages do not always expose the async clipboard API.
  if (!navigator.clipboard) {
    try { Object.defineProperty(navigator, 'clipboard', {value:{writeText:async text => send({action:'copy', text:String(text)})}}); }
    catch (_) {}
  }
})();
