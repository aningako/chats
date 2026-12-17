// Panic mode: Matrix rain covers the chats; media muted, keys swallowed. The app calls window.__chatsPanic(true/false).
// Created by aning with the help of Claude.
(function () {
  if (window.__chatsPanic) return;
  const CH = 'アイウエオカキクケコサシスセソタチツテトナニヌネノハヒフヘホマミムメモヤユヨラリルレロワン0123456789ABCDEF';
  let cv = null, timer = 0, on = false;
  const eat = e => { e.preventDefault(); e.stopImmediatePropagation(); };
  function start() {
    cv = document.createElement('canvas'); cv.id = 'chats-panic';
    cv.style.cssText = 'position:fixed;left:0;top:0;width:100vw;height:100vh;z-index:2147483647;background:#000;cursor:none';
    document.documentElement.appendChild(cv);
    const ctx = cv.getContext('2d'), dpr = window.devicePixelRatio || 1;
    let W, H, fs, cols, drops, frame = 0;
    const size = () => {
      W = cv.width = Math.round(innerWidth * dpr); H = cv.height = Math.round(innerHeight * dpr);
      fs = Math.max(14, Math.round(H / 45)); cols = Math.ceil(W / fs);
      drops = Array.from({ length: cols }, () => (Math.random() < 0.4 ? 1 : -1) * Math.random() * H / fs);
      ctx.fillStyle = '#000'; ctx.fillRect(0, 0, W, H);
    };
    size(); cv._size = size; addEventListener('resize', size);
    timer = setInterval(() => {
      frame++;
      // alternate a light and a stronger fade: a light fade alone leaves dim green that piles up into lines
      ctx.fillStyle = frame % 3 === 0 ? 'rgba(0,0,0,0.3)' : 'rgba(0,0,0,0.12)'; ctx.fillRect(0, 0, W, H);
      ctx.font = fs + 'px monospace';
      for (let i = 0; i < cols; i++) {
        const y = drops[i] * fs;
        if (y > 0) { ctx.fillStyle = Math.random() < 0.08 ? '#d6ffe3' : '#00ff66'; ctx.fillText(CH[Math.floor(Math.random() * CH.length)], i * fs, y); }
        drops[i]++;
        if (y > H && Math.random() > 0.96) drops[i] = 0;
      }
    }, 65);
    for (const t of ['keydown', 'keypress', 'keyup']) addEventListener(t, eat, true);
  }
  function stop() {
    clearInterval(timer);
    for (const t of ['keydown', 'keypress', 'keyup']) removeEventListener(t, eat, true);
    if (cv) { removeEventListener('resize', cv._size); cv.remove(); cv = null; }
  }
  window.__chatsPanic = function (v) {
    v = !!v; if (v === on) return; on = v;
    if (v) start(); else stop();
    document.querySelectorAll('video,audio').forEach(m => {
      if (v) { m.dataset.chatsMuted = m.muted ? '1' : '0'; m.muted = true; }
      else if (m.dataset.chatsMuted === '0') m.muted = false;
    });
  };
})();
