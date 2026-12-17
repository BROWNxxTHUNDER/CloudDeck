import Foundation

/// JavaScript injected into every page at document start.
/// It wraps the Gamepad API (remap, deadzone, mute, virtual pad, rumble shim),
/// taps WebRTC stats for the HUD, applies video filters, and takes screenshots.
enum InjectedJS {
    static let source = #"""
(function () {
  if (window.__cd) return;

  // ---- pretend to be a Home Screen web app (Xbox refuses to stream otherwise)
  try {
    Object.defineProperty(navigator, 'standalone', { get: function () { return true; }, configurable: true });
  } catch (e) {}
  try {
    var realMM = window.matchMedia.bind(window);
    window.matchMedia = function (q) {
      var r = realMM(q);
      if (typeof q === 'string' && /display-mode\s*:\s*(standalone|fullscreen)/i.test(q)) {
        return new Proxy(r, { get: function (t, p) {
          if (p === 'matches') return true;
          var v = t[p];
          return typeof v === 'function' ? v.bind(t) : v;
        } });
      }
      return r;
    };
  } catch (e) {}

  var post = function (o) {
    try { window.webkit.messageHandlers.cd.postMessage(o); } catch (e) {}
  };

  var cfg = { swapAB: false, deadzone: 0.08, invertRY: false, mute: false,
              vpad: false, fit: 'contain', br: 1, co: 1, sa: 1, sharp: false };
  var V = { mask: 0, ax: [0, 0, 0, 0] };
  var NB = 17;

  // ---- rumble shim -------------------------------------------------------
  var shim = {
    type: 'dual-rumble',
    playEffect: function (t, p) {
      p = p || {};
      post({ t: 'rumble', s: p.strongMagnitude || 0, w: p.weakMagnitude || 0, d: p.duration || 0 });
      return Promise.resolve('complete');
    },
    reset: function () {
      post({ t: 'rumble', s: 0, w: 0, d: 0 });
      return Promise.resolve('complete');
    }
  };

  // ---- gamepad wrapping --------------------------------------------------
  function dz(v) {
    var d = cfg.deadzone;
    if (Math.abs(v) < d) return 0;
    var s = v < 0 ? -1 : 1;
    return s * (Math.abs(v) - d) / (1 - d);
  }
  function swapIdx(i) {
    if (cfg.swapAB) { if (i === 0) return 1; if (i === 1) return 0; }
    return i;
  }
  function blank() { return { pressed: false, touched: false, value: 0 }; }

  function snap(g) {
    var buttons = [], i;
    for (i = 0; i < NB; i++) buttons.push(blank());
    var axes = [0, 0, 0, 0];
    if (!cfg.mute) {
      for (i = 0; i < g.buttons.length && i < NB; i++) {
        var b = g.buttons[i];
        buttons[swapIdx(i)] = { pressed: b.pressed, touched: b.touched || b.pressed, value: b.value };
      }
      for (i = 0; i < 4; i++) {
        var a = dz(g.axes[i] || 0);
        if (i === 3 && cfg.invertRY) a = -a;
        axes[i] = a;
      }
    }
    return { id: g.id, index: g.index, connected: true, mapping: g.mapping,
             timestamp: g.timestamp, axes: axes, buttons: buttons,
             vibrationActuator: g.vibrationActuator || shim };
  }

  function vpad() {
    var buttons = [], i;
    for (i = 0; i < NB; i++) {
      var on = !cfg.mute && ((V.mask >> i) & 1) === 1;
      buttons.push({ pressed: on, touched: on, value: on ? 1 : 0 });
    }
    return { id: 'Xbox Wireless Controller (STANDARD GAMEPAD Vendor: 045e Product: 02fd)',
             index: 0, connected: true, mapping: 'standard',
             timestamp: performance.now(),
             axes: cfg.mute ? [0, 0, 0, 0] : V.ax.slice(),
             buttons: buttons, vibrationActuator: shim };
  }

  var origGet = navigator.getGamepads ? navigator.getGamepads.bind(navigator) : function () { return []; };
  navigator.getGamepads = function () {
    var raw = origGet(), out = [], any = false, i;
    for (i = 0; i < raw.length; i++) {
      var g = raw[i];
      if (g) { out[i] = snap(g); any = true; } else { out[i] = null; }
    }
    if (!any && cfg.vpad) out = [vpad(), null, null, null];
    return out;
  };

  function fireGamepadEvent(name) {
    var pad = vpad();
    try {
      window.dispatchEvent(new GamepadEvent(name, { gamepad: pad }));
    } catch (e) {
      var ev = new Event(name); ev.gamepad = pad; window.dispatchEvent(ev);
    }
  }

  // ---- WebRTC stats ------------------------------------------------------
  var pcs = [];
  var RPC = window.RTCPeerConnection || window.webkitRTCPeerConnection;
  if (RPC && window.Proxy) {
    var P = new Proxy(RPC, {
      construct: function (t, args, nt) {
        var pc = Reflect.construct(t, args, nt);
        pcs.push(pc);
        return pc;
      }
    });
    window.RTCPeerConnection = P;
    if (window.webkitRTCPeerConnection) window.webkitRTCPeerConnection = P;
  }

  var last = { bytes: 0, ts: 0, lost: 0, recv: 0, frames: 0 };
  setInterval(function () {
    var live = pcs.filter(function (p) { return p.connectionState !== 'closed'; });
    var pc = live[live.length - 1];
    if (!pc) return;
    pc.getStats().then(function (rep) {
      var o = { t: 'stats' }, now = Date.now(), got = false;
      rep.forEach(function (r) {
        if (r.type === 'inbound-rtp' && (r.kind === 'video' || r.mediaType === 'video')) {
          got = true;
          o.w = r.frameWidth; o.h = r.frameHeight;
          o.dropped = r.framesDropped || 0;
          o.jitter = (r.jitter || 0) * 1000;
          if (r.totalDecodeTime && r.framesDecoded) o.decode = r.totalDecodeTime / r.framesDecoded * 1000;
          var dt = (now - last.ts) / 1000;
          if (last.ts && dt > 0) {
            o.mbps = ((r.bytesReceived - last.bytes) * 8 / dt) / 1e6;
            var dl = (r.packetsLost || 0) - last.lost;
            var dr = (r.packetsReceived || 0) - last.recv;
            o.loss = (dr + dl) > 0 ? 100 * dl / (dr + dl) : 0;
            o.fps = r.framesPerSecond != null ? r.framesPerSecond
                  : (r.framesDecoded - last.frames) / dt;
          }
          last.bytes = r.bytesReceived; last.lost = r.packetsLost || 0;
          last.recv = r.packetsReceived || 0; last.frames = r.framesDecoded || 0; last.ts = now;
        }
        if (r.type === 'candidate-pair' && r.currentRoundTripTime != null &&
            (r.selected || r.nominated) && r.state === 'succeeded') {
          o.rtt = r.currentRoundTripTime * 1000;
        }
      });
      if (got) post(o);
    }).catch(function () {});
  }, 1000);

  // ---- video filters & fit ----------------------------------------------
  function ensureSvg() {
    if (document.getElementById('__cdsvg') || !document.body) return;
    var d = document.createElement('div');
    d.id = '__cdsvg';
    d.style.cssText = 'position:absolute;width:0;height:0;overflow:hidden';
    d.innerHTML = '<svg xmlns="http://www.w3.org/2000/svg" width="0" height="0"><filter id="__cdsharp">' +
      '<feConvolveMatrix order="3" preserveAlpha="true" kernelMatrix="0 -0.5 0 -0.5 3 -0.5 0 -0.5 0"/></filter></svg>';
    document.body.appendChild(d);
  }
  function applyVideo() {
    var st = document.getElementById('__cdstyle');
    if (!st) {
      st = document.createElement('style'); st.id = '__cdstyle';
      (document.head || document.documentElement).appendChild(st);
    }
    ensureSvg();
    var f = 'brightness(' + cfg.br + ') contrast(' + cfg.co + ') saturate(' + cfg.sa + ')';
    if (cfg.sharp) f += ' url(#__cdsharp)';
    st.textContent = 'video{filter:' + f + ' !important;object-fit:' + cfg.fit + ' !important;}';
  }
  document.addEventListener('DOMContentLoaded', applyVideo);

  // ---- state / url reporting --------------------------------------------
  var lastLive = null, lastHref = '';
  setInterval(function () {
    var v = document.querySelector('video');
    var live = !!(v && v.readyState > 2 && !v.paused && v.videoWidth > 0);
    if (live !== lastLive) { lastLive = live; post({ t: 'state', live: live }); }
    if (location.href !== lastHref) {
      lastHref = location.href;
      post({ t: 'url', u: location.href, title: document.title || '' });
    }
  }, 1000);

  // ---- screenshot --------------------------------------------------------
  function shot() {
    var v = document.querySelector('video');
    if (!v || !v.videoWidth) { post({ t: 'toast', m: 'No video playing' }); return; }
    var c = document.createElement('canvas');
    c.width = v.videoWidth; c.height = v.videoHeight;
    c.getContext('2d').drawImage(v, 0, 0);
    try { post({ t: 'shot', d: c.toDataURL('image/jpeg', 0.92) }); }
    catch (e) { post({ t: 'toast', m: 'Capture blocked by the page' }); }
  }

  window.__cd = {
    setCfg: function (o) {
      var wasV = cfg.vpad;
      for (var k in o) { if (Object.prototype.hasOwnProperty.call(o, k)) cfg[k] = o[k]; }
      applyVideo();
      if (cfg.vpad && !wasV) fireGamepadEvent('gamepadconnected');
      if (!cfg.vpad && wasV) fireGamepadEvent('gamepaddisconnected');
    },
    v: function (mask, a, b, c, d) { V.mask = mask; V.ax = [a, b, c, d]; },
    shot: shot
  };
})();
"""#
}
