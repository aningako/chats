// Chats only: hide the Facebook top bar; links/in-page navigation to the rest of Facebook open in the browser.
(function () {
  if (!/(^|\.)facebook\.com$/.test(location.hostname)) return;
  const st = document.createElement('style');
  // FB's theme classes (.__fb-dark-mode) set --header-height again, so zero it everywhere; no page-level scrollbar
  st.textContent = '*{--header-height:0px !important}html:root{overflow:hidden !important;scrollbar-width:none !important}' +
    'div[role="banner"]{display:none !important}' +
    'div[role="main"],div[role="navigation"]{top:0 !important}';
  const put = () => (document.head || document.documentElement).appendChild(st);
  // WebView2 runs this before <html> exists: wait for the DOM, then keep our style last in <head>
  if (document.documentElement) put(); else document.addEventListener('DOMContentLoaded', put);
  document.addEventListener('DOMContentLoaded', () => { if (document.head && st.parentNode !== document.head) document.head.appendChild(st); });
  const OK = /^\/(messages|t\/|login|checkpoint|two_step_verification|two_factor|recover|auth_platform|dialog|privacy\/consent|confirmemail|cookie|security|device-based|logout)/;
  const out = u => { try { window.chrome.webview.postMessage(JSON.stringify({ n: 'open', d: String(u) })); } catch (e) {} };
  document.addEventListener('click', e => {
    const a = e.target && e.target.closest && e.target.closest('a[href]');
    if (!a) return;
    let u; try { u = new URL(a.href, location.href); } catch (_) { return; }
    if (/(^|\.)facebook\.com$/.test(u.hostname) && !OK.test(u.pathname)) { e.preventDefault(); e.stopImmediatePropagation(); out(u.href); }
  }, true);
  const guard = () => {
    if (OK.test(location.pathname)) return;
    if (location.pathname === '/' || location.pathname === '/home.php') { location.replace('/messages/'); return; }
    out(location.href); history.back();
    setTimeout(() => { if (!OK.test(location.pathname)) location.replace('/messages/'); }, 400);
  };
  for (const k of ['pushState', 'replaceState']) {
    const f = history[k];
    history[k] = function () { const r = f.apply(this, arguments); setTimeout(guard, 0); return r; };
  }
  window.addEventListener('popstate', () => setTimeout(guard, 0));
  guard();
})();
