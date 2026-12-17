// Web notifications -> native (app shows a tray notification + chime).
(function () {
  const post = (n, d) => { try { window.chrome.webview.postMessage(JSON.stringify({ n: n, d: d })); } catch (e) {} };
  function N(title, o) { post('notify', { title: String(title || ''), body: String((o && o.body) || '') }); this.title = title; this.onclick = null; this.onclose = null; }
  N.prototype.close = function () {}; N.prototype.addEventListener = function () {};
  N.permission = 'granted';
  N.requestPermission = function (cb) { if (cb) cb('granted'); return Promise.resolve('granted'); };
  window.Notification = N;
  if (window.ServiceWorkerRegistration) ServiceWorkerRegistration.prototype.showNotification = function (t, o) { post('notify', { title: String(t || ''), body: String((o && o.body) || '') }); return Promise.resolve(); };
})();
