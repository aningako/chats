// CRT power-off / power-on for the show/hide hotkey: the chat blurs, squeezes into a bright line, then a dot, then black;
// showing runs it backwards and ends by sharpening from blurred to clear. The app calls window.__chatsCRT('off' | 'on').  Created by aning with the help of Claude.
(function () {
  if (window.__chatsCRT) return;
  const CSS = `
html[data-chats-crt]{background:#000!important;transform-origin:50% 50%;overflow:hidden!important}
html[data-chats-crt=off]{animation:chats-crt-off .5s ease-in forwards}
html[data-chats-crt=on]{animation:chats-crt-on .6s ease-out both}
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
    window.__chatsCRTt = setTimeout(() => { if (h.getAttribute('data-chats-crt') === 'on') h.removeAttribute('data-chats-crt'); }, 750);
  };
})();
