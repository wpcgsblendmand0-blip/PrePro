import Foundation

// Installed at document start in every frame of an AR page. A child can
// request expansion of its own frame only. No page data crosses this bridge.
enum WindowMedia {
    static func source(quiet: Bool) -> String {
        script.replacingOccurrences(of:"__initialQuiet__",with:quiet ? "true" : "false")
    }
    static let script = #"""
(() => {
  if (window.preproWindow) return;
  let quiet = __initialQuiet__, fit = null, exitButton = null;
  const pref = new WeakMap(), players = new Set();
  const media = HTMLMediaElement.prototype;
  const muted = Object.getOwnPropertyDescriptor(media, "muted");
  function prepare(el) {
    if (!(el instanceof HTMLMediaElement)) return;
    if (el instanceof HTMLVideoElement && !el.playsInline) el.playsInline = true;
    if (!pref.has(el)) pref.set(el, muted.get.call(el));
    players.add(el);
    if (quiet && !muted.get.call(el)) muted.set.call(el, true);
  }
  if (muted && muted.configurable) {
    Object.defineProperty(media, "muted", { ...muted, set(value) {
      pref.set(this, !!value);
      muted.set.call(this, quiet || !!value);
    }});
  }
  const play = media.play;
  media.play = function(...args) { prepare(this); return play.apply(this,args); };
  function send(w, command) {
    if (w) w.postMessage({preproMedia:command}, "*");
  }
  function frame(el) { if (el.contentWindow) send(el.contentWindow, quiet ? "quiet" : "selected"); }
  function scan(el) {
    if (!el || el.nodeType !== 1) return;
    if (el.matches("video,audio")) prepare(el);
    else if (el.matches("iframe")) frame(el);
    el.querySelectorAll("video,audio").forEach(prepare);
    el.querySelectorAll("iframe").forEach(frame);
  }
  function select(silent) {
    quiet = silent;
    document.querySelectorAll("video,audio").forEach(prepare);
    for (const el of players) {
      if (!el.isConnected && el.paused) { players.delete(el); continue; }
      muted.set.call(el, quiet || !!pref.get(el));
    }
    document.querySelectorAll("iframe").forEach(frame);
  }
  for (const name of ["play","loadedmetadata","volumechange","webkitbeginfullscreen"]) {
    document.addEventListener(name, e => {
      const el = e.target;
      if (!(el instanceof HTMLMediaElement)) return;
      if (name === "volumechange" && !quiet) pref.set(el, muted.get.call(el));
      prepare(el);
      if (name === "webkitbeginfullscreen") {
        try { nativeExit?.call(el); } catch {}
        expand(el);
      }
    }, true);
  }
  const nativeExit = HTMLVideoElement.prototype.webkitExitFullscreen;
  const style = document.createElement("style");
  style.textContent = [
    'html[data-prepro-wrap], body[data-prepro-wrap]{overflow:hidden!important}',
    '[data-prepro-wrap]{transform:none!important;perspective:none!important;filter:none!important;contain:none!important;clip-path:none!important;isolation:auto!important;overflow:visible!important;z-index:auto!important}',
    '[data-prepro-fit]{position:fixed!important;inset:0!important;margin:0!important;padding:0!important;width:100vw!important;height:100vh!important;max-width:none!important;max-height:none!important;transform:none!important;background:black!important;z-index:2147483646!important;object-fit:contain!important}',
    '[data-prepro-fit] video{object-fit:contain!important;max-width:100%!important;max-height:100%!important}'
  ].join("\n");
  function notify() {
    for (const n of ["fullscreenchange","webkitfullscreenchange"]) {
      document.dispatchEvent(new Event(n,{bubbles:true}));
    }
    window.dispatchEvent(new Event("resize"));
  }
  function exit(emit = true) {
    if (!fit) return Promise.resolve();
    const old = fit; fit = null;
    old.removeAttribute("data-prepro-fit");
    document.querySelectorAll("[data-prepro-wrap]").forEach(n => n.removeAttribute("data-prepro-wrap"));
    exitButton?.remove(); exitButton = null;
    if (old.tagName === "IFRAME") send(old.contentWindow,"exit");
    if (emit && parent !== window) send(parent,"collapse");
    notify();
    return Promise.resolve();
  }
  function expand(el) {
    if (!el || fit === el) return Promise.resolve();
    if (fit) exit(false);
    if (!style.isConnected) (document.head || document.documentElement).append(style);
    fit = el;
    for (let p=el.parentElement; p; p=p.parentElement) p.setAttribute("data-prepro-wrap","");
    el.setAttribute("data-prepro-fit","");
    if (parent !== window) send(parent,"expand");
    else {
      exitButton = document.createElement("button");
      exitButton.type = "button";
      exitButton.textContent = "↙";
      exitButton.setAttribute("aria-label","Exit window fullscreen");
      exitButton.style.cssText = "all:initial;position:fixed;right:9px;top:9px;width:36px;height:36px;border-radius:50%;background:#10141bb8;color:white;text-align:center;font:22px/36px system-ui;z-index:2147483647;cursor:pointer";
      exitButton.onclick = e => { e.preventDefault(); exit(); };
      document.documentElement.append(exitButton);
    }
    notify();
    return Promise.resolve();
  }
  function fitPlayer() {
    if (fit) { exit(); return true; }
    const area = el => { const r=el.getBoundingClientRect(); return r.width*r.height; };
    const target=[...document.querySelectorAll("video,iframe")].sort((a,b)=>area(b)-area(a))[0];
    if (!target) return false;
    expand(target);
    if (target.tagName === "IFRAME") send(target.contentWindow,"fit");
    return true;
  }
  function define(object, name, descriptor) {
    try { Object.defineProperty(object,name,{configurable:true,...descriptor}); } catch {}
  }
  for (const name of ["requestFullscreen","webkitRequestFullscreen","webkitRequestFullScreen"])
    define(Element.prototype,name,{value:function(){ return expand(this); }});
  for (const name of ["webkitEnterFullscreen","webkitEnterFullScreen"])
    define(HTMLVideoElement.prototype,name,{value:function(){ return expand(this); }});
  for (const name of ["webkitExitFullscreen","webkitExitFullScreen"])
    define(HTMLVideoElement.prototype,name,{value:()=>exit()});
  for (const name of ["exitFullscreen","webkitExitFullscreen","webkitCancelFullScreen"])
    define(document,name,{value:()=>exit()});
  for (const name of ["fullscreenElement","webkitFullscreenElement","webkitCurrentFullScreenElement"])
    define(document,name,{get:()=>fit});
  for (const name of ["fullscreenEnabled","webkitFullscreenEnabled"])
    define(document,name,{get:()=>true});
  define(document,"webkitIsFullScreen",{get:()=>!!fit});
  const mode = HTMLVideoElement.prototype.webkitSetPresentationMode;
  if (mode) define(HTMLVideoElement.prototype,"webkitSetPresentationMode",{value:function(value) {
    if (value === "fullscreen") return expand(this);
    if (fit && value === "inline") return exit();
    return mode.call(this,value);
  }});
  addEventListener("message", e => {
    const command = e.data?.preproMedia;
    if (!command) return;
    if (parent !== window && e.source === parent) {
      if (command === "quiet" || command === "selected") select(command === "quiet");
      if (command === "exit") exit(false);
      if (command === "fit" && !fit) fitPlayer();
      return;
    }
    const child = [...document.querySelectorAll("iframe")].find(f=>f.contentWindow === e.source);
    if (!child) return;
    if (command === "ready") frame(child);
    if (command === "expand") expand(child);
    if (command === "collapse" && fit === child) exit();
  });
  new MutationObserver(records => {
    for (const r of records) {
      if (r.type === "attributes") prepare(r.target);
      else r.addedNodes.forEach(scan);
    }
    if (fit && !fit.isConnected) exit();
    for (const el of players) if (!el.isConnected && el.paused) players.delete(el);
  }).observe(document,{childList:true,subtree:true,attributes:true,attributeFilter:["playsinline"]});
  Object.defineProperty(window,"preproWindow",{value:{select,fitPlayer,exit}});
  if (parent !== window) send(parent,"ready");
  scan(document.documentElement);
})();
"""#
}
