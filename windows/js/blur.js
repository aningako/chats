// Privacy blur: the app adds/removes html.chats-blur when its window loses/gets focus.
(function () {
  const st = document.createElement('style');
  st.textContent = 'html body{transition:filter .12s ease}html.chats-blur body{filter:blur(18px) brightness(.6) !important}';
  const put = () => (document.head || document.documentElement).appendChild(st);
  if (document.documentElement) put(); else document.addEventListener('DOMContentLoaded', put);
})();
