// CRT power-off / power-on for the show/hide hotkey: the chat squeezes into a bright line, then a dot, then black
// (and back). The app calls window.__chatsCRT('off' | 'on').  Created by aning with the help of Claude.
(function () {
  if (window.__chatsCRT) return;
  const CSS = `
html[data-chats-crt]{background:#000!important;transform-origin:50% 50%;overflow:hidden!important}
html[data-chats-crt=off]{animation:chats-crt-off .34s cubic-bezier(.55,0,.85,.35) forwards}
html[data-chats-crt=on]{animation:chats-crt-on .45s cubic-bezier(.15,.7,.3,1) both}
@keyframes chats-crt-off{
  0%{transform:scale(1,1);filter:none;opacity:1}
  55%{transform:scale(1,.004);filter:brightness(4) saturate(0)}
  82%{transform:scale(.015,.004);filter:brightness(14) saturate(0);opacity:1}
  100%{transform:scale(0,0);filter:brightness(14) saturate(0);opacity:0}}
@keyframes chats-crt-on{
  0%{transform:scale(0,.004);filter:brightness(14) saturate(0);opacity:0}
  12%{transform:scale(.015,.004);opacity:1}
  45%{transform:scale(1,.004);filter:brightness(4) saturate(0)}
  100%{transform:scale(1,1);filter:none;opacity:1}}`;
  function style() {
    if (document.getElementById('chats-crt-css')) return;
    const s = document.createElement('style'); s.id = 'chats-crt-css'; s.textContent = CSS;
    (document.head || document.documentElement).appendChild(s);
  }
  window.__chatsCRT = function (mode) {
    const h = document.documentElement; if (!h) return;
    style();
    if (mode === 'off') { h.setAttribute('data-chats-crt', 'off'); return; }
    h.removeAttribute('data-chats-crt'); void h.offsetWidth;          // restart the animation even mid-way
    h.setAttribute('data-chats-crt', 'on');
    clearTimeout(window.__chatsCRTt);
    window.__chatsCRTt = setTimeout(() => { if (h.getAttribute('data-chats-crt') === 'on') h.removeAttribute('data-chats-crt'); }, 600);
  };
})();
