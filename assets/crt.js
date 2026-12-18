// Show/hide hotkey animation. The app calls window.__chatsCRT('off' | 'on').
//   off: the text on screen "encrypts" into green gibberish, the chat blurs, squeezes into a bright line, a dot, black
//   on : the reverse: dot, line, opens blurred and still encrypted, then sharpens while every letter decrypts back
// Only text nodes in view are touched (never the message box), each is put back exactly, and a node the page changed
// meanwhile (a new message) is left alone.  Created by aning with the help of Claude.
(function () {
  if (window.__chatsCRT) return;
  const CSS = `
html[data-chats-crt]{background:#000!important;transform-origin:50% 50%;overflow:hidden!important}
html[data-chats-crt=off]{animation:chats-crt-off .5s ease-in forwards}
html[data-chats-crt=on]{animation:chats-crt-on .6s ease-out both}
html[data-chats-dec] body *{color:#00ff66!important;text-shadow:0 0 6px rgba(0,255,102,.45)!important}
@keyframes chats-crt-off{
  0%{transform:scale(1,1);filter:blur(0px) brightness(1) saturate(1);opacity:1}
  40%{transform:scale(1,1);filter:blur(14px) brightness(.8) saturate(1)}
  70%{transform:scale(1,.004);filter:blur(4px) brightness(4) saturate(0)}
  88%{transform:scale(.015,.004);filter:blur(0px) brightness(14) saturate(0);opacity:1}
  100%{transform:scale(0,0);filter:blur(0px) brightness(14) saturate(0);opacity:0}}
@keyframes chats-crt-on{
  0%{transform:scale(0,.004);filter:blur(0px) brightness(14) saturate(0);opacity:0}
  8%{transform:scale(.015,.004);filter:blur(0px) brightness(14) saturate(0);opacity:1}
  30%{transform:scale(1,.004);filter:blur(4px) brightness(4) saturate(0)}
  55%{transform:scale(1,1);filter:blur(14px) brightness(.8) saturate(1)}
  100%{transform:scale(1,1);filter:blur(0px) brightness(1) saturate(1);opacity:1}}`;
  // Mac (WebKit, old Intel GPUs): an animated blur over the whole page + restyling every element stuttered badly.
  // Lite = same squeeze to a line and a dot, but only transform/opacity (the GPU does those for free) and only the text in view goes green.
  const LITE = !!(window.webkit && window.webkit.messageHandlers);
  const CSS_LITE = `
html[data-chats-crt]{background:#000!important;overflow:hidden!important}
html[data-chats-crt] body{transform-origin:50% 50%;will-change:transform,opacity}
html[data-chats-crt=off] body{animation:chats-crt-off .5s ease-in forwards}
html[data-chats-crt=on] body{animation:chats-crt-on .6s ease-out both}
[data-chats-g]{color:#00ff66!important}
@keyframes chats-crt-off{
  0%{transform:scale(1,1);opacity:1}
  45%{transform:scale(1,1);opacity:.85}
  70%{transform:scale(1,.004);opacity:1}
  88%{transform:scale(.015,.004);opacity:1}
  100%{transform:scale(0,0);opacity:0}}
@keyframes chats-crt-on{
  0%{transform:scale(0,.004);opacity:0}
  8%{transform:scale(.015,.004);opacity:1}
  30%{transform:scale(1,.004);opacity:1}
  55%{transform:scale(1,1);opacity:.85}
  100%{transform:scale(1,1);opacity:1}}`;
  const GLYPHS = '!<>-_\\/[]{}=+*^?#$%&@ABCDEFXYZabcdefxyz0123456789';
  const ENCRYPT_MS = 300, DECRYPT_START = 150, DECRYPT_MS = 750;
  const saved = new Map();          // text node -> { orig, chars, th, last }
  let tick = 0, later = 0, endT = 0;
  const h = () => document.documentElement;

  function style() {
    if (document.getElementById('chats-crt-css')) return;
    const s = document.createElement('style'); s.id = 'chats-crt-css'; s.textContent = LITE ? CSS_LITE : CSS;
    (document.head || h()).appendChild(s);
  }
  function inView() {
    const out = [], H = innerHeight, W = innerWidth;
    if (!document.body) return out;
    const w = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, { acceptNode(n) {
      const p = n.parentElement;
      if (!p || !n.data.trim() || /^(SCRIPT|STYLE|NOSCRIPT|TEXTAREA)$/.test(p.tagName) || p.isContentEditable) return NodeFilter.FILTER_REJECT;
      return NodeFilter.FILTER_ACCEPT;
    } });
    let n;
    while ((n = w.nextNode()) && out.length < (LITE ? 300 : 800)) {
      const r = n.parentElement.getBoundingClientRect();
      if (r.width && r.bottom > 0 && r.top < H && r.right > 0 && r.left < W) out.push(n);
    }
    return out;
  }
  // p = 0..1. encrypting: char i is gibberish once p passes its threshold; decrypting: it stays gibberish until then
  function frame(nodes, p, encrypting) {
    for (const n of nodes) {
      let r = saved.get(n);
      if (r && n.data !== r.last) { saved.delete(n); if (LITE && n.parentElement) n.parentElement.removeAttribute('data-chats-g'); continue; }       // the page changed it: hands off
      if (!r) {
        if (!n.isConnected) continue;
        const chars = Array.from(n.data);                              // code points: emoji stay whole
        r = { orig: n.data, chars, th: chars.map(() => Math.random()), last: n.data }; saved.set(n, r);
        if (LITE) n.parentElement.setAttribute('data-chats-g', '');
      }
      let s = '';
      for (let i = 0; i < r.chars.length; i++) {
        const c = r.chars[i], hidden = encrypting ? r.th[i] < p : r.th[i] >= p;
        s += hidden && c.trim() ? GLYPHS[(Math.random() * GLYPHS.length) | 0] : c;
      }
      if (s !== n.data) n.data = s;
      r.last = n.data;
    }
  }
  function restore() {
    for (const [n, r] of saved) {
      if (n.isConnected && n.data === r.last) n.data = r.orig;
      if (LITE && n.parentElement) n.parentElement.removeAttribute('data-chats-g');
    }
    saved.clear();
    h().removeAttribute('data-chats-dec');
  }
  function stop() { clearInterval(tick); clearTimeout(later); clearTimeout(endT); }

  window.__chatsCRT = function (mode) {
    const root = h(); if (!root) return;
    style(); stop();
    if (mode === 'off') {
      const nodes = inView(), t0 = Date.now();
      root.setAttribute('data-chats-dec', '');
      tick = setInterval(() => {
        const p = Math.min(1, (Date.now() - t0) / ENCRYPT_MS);
        frame(nodes, p, true);
        if (p >= 1) { clearInterval(tick); root.setAttribute('data-chats-crt', 'off'); }
      }, LITE ? 60 : 33);
      later = setTimeout(restore, ENCRYPT_MS + 600);                  // the window is hidden by then: put the text back
      return;
    }
    // on: everything in view starts encrypted (unseen: the CRT starts as a dot), then decrypts while it sharpens
    const nodes = inView(), t0 = Date.now();
    root.setAttribute('data-chats-dec', '');
    frame(nodes, 0, false);
    root.removeAttribute('data-chats-crt'); void root.offsetWidth;     // restart the animation even mid-way
    root.setAttribute('data-chats-crt', 'on');
    tick = setInterval(() => {
      const p = Math.max(0, Math.min(1, (Date.now() - t0 - DECRYPT_START) / DECRYPT_MS));
      frame(nodes, p, false);
      if (p >= 1) { clearInterval(tick); restore(); }
    }, LITE ? 60 : 33);
    endT = setTimeout(() => { if (root.getAttribute('data-chats-crt') === 'on') root.removeAttribute('data-chats-crt'); }, 750);
  };
})();
