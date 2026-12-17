// Dark mode only: keep Messenger in its dark theme; invert the login page (it has no dark version).
(function () {
  const go = () => {
    const st = document.createElement('style');
    st.textContent = 'html.chats-invert{filter:invert(.9) hue-rotate(180deg);background:#fff}' +
      'html.chats-invert img,html.chats-invert video,html.chats-invert svg image{filter:invert(1) hue-rotate(180deg)}';
    (document.head || document.documentElement).appendChild(st);
    const fix = () => {
      const h = document.documentElement;
      if (h.classList.contains('__fb-light-mode')) { h.classList.remove('__fb-light-mode'); h.classList.add('__fb-dark-mode'); }
      const loginPage = !h.classList.contains('__fb-dark-mode') && !!document.querySelector('input[name="email"],input[name="pass"]');
      h.classList.toggle('chats-invert', loginPage);
    };
    fix();
    new MutationObserver(fix).observe(document.documentElement, { attributes: true, attributeFilter: ['class'] });
    setInterval(fix, 1000);
  };
  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', go); else go();
})();
