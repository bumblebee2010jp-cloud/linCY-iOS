const assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
let connected=true,fail=false,resize=0;
const clicks={controls:0,fit:0,devices:0},requests=[],appended=[],events={};
const selectors={'.stream-fullscreen-menu button':'controls','.stream-fit-toggle':'fit','.modal-header-controls .modal-close:last-child':'devices'};
const dialog={dataset:{udid:'samsung-device'},querySelector(s){const key=selectors[s];return key?{click(){clicks[key]++;}}:null;}};
const document={head:{append:e=>appended.push(e)},createElement:tag=>({tag}),querySelector:s=>s==='dialog.connect-modal[open]'&&connected?dialog:null};
const window={dispatchEvent(){resize++;},addEventListener:(n,fn)=>events[n]=fn,visualViewport:{addEventListener:(n,fn)=>events['visual-'+n]=fn}};
vm.runInNewContext(fs.readFileSync(require('node:path').join(__dirname,'../linCY/NativeBridge.js'),'utf8'),{document,window,Event:class{},setTimeout:fn=>fn(),fetch:async(url,options)=>{requests.push({url,options});return {ok:!fail,json:async()=>fail?{error:'not permitted'}:{ok:true,mode:JSON.parse(options.body).mode}};}});
(async()=>{
 for(const action of ['controls','fit','devices'])await window.WSScrcpyNative.action(action);
 assert.deepEqual(clicks,{controls:1,fit:1,devices:1});
 for(const udid of ['samsung-device','huawei-device','192.168.1.91:5555']){
  dialog.dataset.udid=udid;
  for(const mode of ['landscape','portrait','auto']){
   await window.WSScrcpyNative.action('device-'+mode);
   assert.deepEqual(JSON.parse(requests.at(-1).options.body),{udid,mode});
   assert.equal(requests.at(-1).options.credentials,'same-origin');
  }
 }
 fail=true;await assert.rejects(window.WSScrcpyNative.action('device-landscape'),/not permitted/);
 connected=false;await assert.rejects(window.WSScrcpyNative.action('device-auto'),/先连接/);
 assert.match(appended[1].content,/viewport-fit=cover/);
 assert.match(appended[1].content,/user-scalable=yes/);
 assert.match(appended[0].textContent,/max-width:calc\(100vw - 16px\)/);
 assert.match(appended[0].textContent,/not\(\.connect-modal\):not\(\.detached-stream\)/);
 assert.match(appended[0].textContent,/min-width:44px/);
 console.log('Passed: original 1.0 menu/viewport behavior, brand-independent current-device targeting, all rotation modes, errors.');
})().catch(e=>{console.error(e);process.exitCode=1;});
