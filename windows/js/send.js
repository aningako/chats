// Send detection (Enter in the composer, or the Send button) + a short green glow along the bottom.
(function () {
  const go = () => {
    const st = document.createElement('style');
    st.textContent = '@keyframes chatsGlow{0%{opacity:0;transform:scaleX(.2)}25%{opacity:1;transform:scaleX(1)}100%{opacity:0;transform:scaleX(1)}}' +
      '#chats-glow{position:fixed;left:0;right:0;bottom:0;height:90px;pointer-events:none;z-index:2147483647;opacity:0;' +
      'background:radial-gradient(ellipse at 50% 100%,rgba(0,255,102,.45),rgba(0,255,102,0) 70%)}' +
      '#chats-glow.go{animation:chatsGlow .55s ease-out}';
    (document.head || document.documentElement).appendChild(st);
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', go); else go();
  let last = 0;
  const sent = () => {
    const now = Date.now(); if (now - last < 300) return; last = now;
    try { window.chrome.webview.postMessage(JSON.stringify({ n: 'sent' })); } catch (e) {}
    let g = document.getElementById('chats-glow');
    if (!g) { g = document.createElement('div'); g.id = 'chats-glow'; document.body.appendChild(g); }
    g.classList.remove('go'); void g.offsetWidth; g.classList.add('go');
  };
  document.addEventListener('keydown', e => {
    if (e.key !== 'Enter' || e.shiftKey || e.isComposing) return;
    const t = e.target;
    if (t && t.isContentEditable && (t.innerText || '').trim()) sent();
  }, true);
  document.addEventListener('click', e => {
    const b = e.target && e.target.closest && e.target.closest('[aria-label]');
    if (b && /^(send|press enter to send)/i.test(b.getAttribute('aria-label') || '')) sent();
  }, true);
})();
