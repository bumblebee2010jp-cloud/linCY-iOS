(() => {
    'use strict';
    const style = document.createElement('style');
    // Scope dialog adaptations to management forms. Stream dialogs retain the
    // server's viewport, canvas and touch-layer geometry without any overrides.
    style.textContent = `
        html,body{background:#000!important}
        .stream-fullscreen-actions{display:none!important}
        dialog.detached-stream{border:0!important;border-radius:0!important}
        dialog.modal:not(.connect-modal):not(.detached-stream){
            box-sizing:border-box!important;padding:0!important;margin:auto!important;
            width:min(720px,calc(100vw - 16px))!important;min-width:0!important;
            max-width:calc(100vw - 16px)!important;max-height:calc(100dvh - 16px)!important;
            overflow:hidden!important;
        }
        dialog.modal:not(.connect-modal):not(.detached-stream) .modal-frame{
            box-sizing:border-box!important;width:100%!important;min-width:0!important;max-width:100%!important;
            max-height:calc(100dvh - 16px)!important;overflow:hidden!important;
            display:flex!important;flex-direction:column!important;
        }
        dialog.modal:not(.connect-modal):not(.detached-stream) .modal-header{
            box-sizing:border-box!important;position:relative!important;flex:0 0 auto!important;
            width:100%!important;min-width:0!important;padding:8px 12px!important;gap:8px!important;
        }
        dialog.modal:not(.connect-modal):not(.detached-stream) .modal-title{
            min-width:0!important;flex:1 1 auto!important;overflow-wrap:anywhere;
        }
        dialog.modal:not(.connect-modal):not(.detached-stream) .modal-header-controls{gap:8px!important;flex-shrink:0!important}
        dialog.modal:not(.connect-modal):not(.detached-stream) .modal-close{
            box-sizing:border-box!important;flex-shrink:0!important;min-width:44px!important;min-height:44px!important;touch-action:manipulation;
        }
        dialog.modal:not(.connect-modal):not(.detached-stream) .modal-body{
            box-sizing:border-box!important;flex:1 1 auto!important;min-height:0!important;
            min-width:0!important;max-width:100%!important;overflow:auto!important;padding:12px!important;
        }
        dialog.modal:not(.connect-modal):not(.detached-stream) .modal-footer{
            box-sizing:border-box!important;flex:0 0 auto!important;min-width:0!important;flex-wrap:wrap!important;gap:8px!important;
        }
        dialog.settings-modal input,dialog.settings-modal select,dialog.settings-modal textarea{
            box-sizing:border-box!important;min-width:0!important;max-width:100%!important;font-size:16px!important;
        }
        @media(max-width:600px){
            dialog.settings-modal .settings-item{
                grid-template-columns:[labels controls] minmax(0,1fr)!important;
                min-width:0!important;gap:8px!important;
            }
            dialog.settings-modal .settings-item>*{grid-column:1 / -1!important;min-width:0!important;max-width:100%!important}
            dialog.settings-modal .settings-control{flex-wrap:wrap!important}
            dialog.settings-modal .settings-control>*,dialog.settings-modal .settings-btn{max-width:100%!important;white-space:normal!important;overflow-wrap:anywhere}
            dialog.settings-modal .settings-card{box-sizing:border-box!important;min-width:0!important;padding:4px 10px!important}
            dialog.settings-modal .settings-tabs{min-width:0!important;flex-wrap:wrap!important}
            dialog.settings-modal .settings-status{padding-left:0!important;overflow-wrap:anywhere!important}
        }
    `;
    document.head.append(style);
    const viewportContent='width=device-width,initial-scale=1,minimum-scale=0.25,maximum-scale=5,user-scalable=yes,viewport-fit=cover';
    const ensureViewport = () => {
        let viewport = document.querySelector('meta[name="viewport"]');
        if (!viewport) { viewport=document.createElement('meta');viewport.name='viewport';document.head.append(viewport); }
        if (viewport.content !== viewportContent) viewport.content=viewportContent;
    };
    ensureViewport();
    // Login/SPA navigation may replace the viewport with desktop defaults.
    if (typeof MutationObserver !== 'undefined') {
        new MutationObserver(ensureViewport).observe(document.head,{childList:true,subtree:true,attributes:true,attributeFilter:['content']});
    }
    const notify = () => window.dispatchEvent(new Event('resize'));
    window.WSScrcpyNative = { async action(name) {
        const dialog=document.querySelector('dialog.connect-modal[open]');
        if (!dialog) {
            if (name.startsWith('device-')) throw new Error('请先连接安卓设备投屏');
            return;
        }
        if (name.startsWith('device-')) {
            const mode=name.slice(7);
            if (!['portrait','landscape','auto'].includes(mode)) throw new Error('无效的方向');
            const udid=dialog.dataset.udid;
            if (!udid) throw new Error('无法识别当前投屏设备');
            const response=await fetch('/api/devices/orientation', {
                method:'POST',credentials:'same-origin',headers:{'Content-Type':'application/json'},
                body:JSON.stringify({udid,mode})
            });
            const result=await response.json().catch(()=>({error:'服务器返回了无效响应'}));
            if (!response.ok || !result.ok) throw new Error(result.error || '切换失败，请以管理员登录');
            notify();
            return {mode:result.mode};
        }
        if (name==='controls') dialog.querySelector('.stream-fullscreen-menu button')?.click();
        if (name==='fit') dialog.querySelector('.stream-fit-toggle')?.click();
        if (name==='devices') dialog.querySelector('.modal-header-controls .modal-close:last-child')?.click();
        notify();
    }};
    window.visualViewport?.addEventListener('resize',notify);
    window.addEventListener('orientationchange',()=>setTimeout(notify,150));
})();
