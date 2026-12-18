// Chats look: fonts, colours, flowing gradient bubbles and text size on top of Messenger.
// The app calls window.__chatsTheme(style, size). Styles: hyper | mono | console | messenger. Sizes: small | normal | large.
// Fonts: Inter and JetBrains Mono (SIL Open Font License 1.1, see assets/fonts). Created by aning with the help of Claude.
(function () {
  if (window.__chatsTheme) return;
  if (!/(^|\.)(facebook|messenger)\.com$/.test(location.hostname)) return;
  const FACES = __FACES__;
  const SANS = "'Chats Inter','Segoe UI',system-ui,-apple-system,'Segoe UI Emoji','Apple Color Emoji',sans-serif";
  const MONO = "'Chats Mono',ui-monospace,Menlo,Consolas,'Segoe UI Emoji','Apple Color Emoji',monospace";
  const ACCENT_VARS = ['--accent', '--base-blue', '--text-badge-info-background', '--focus-ring-blue', '--progress-ring-blue-foreground',
    '--switch-active', '--toggle-active-background', '--input-label-color-highlighted', '--primary-button-background', '--dataviz-blue-primary'];
  const LINK_VARS = ['--blue-link', '--toast-text-link', '--primary-deemphasized-button-text', '--primary-deemphasized-button-icon'];
  const STYLES = {
    hyper:    { accent: '#2F6BFF', link: '#7FA2FF', soft: '47,107,255', hot: '#FF2E4D', bubble: '#2F6BFF', grad: 'linear-gradient(170deg,#2F6BFF 15%,#FF2E4D 90%)', font: 'mix' },
    mono:     { accent: '#00C853', link: '#4EE08A', soft: '0,200,83',   hot: '#00C853', bubble: '#0B7A43', grad: null, font: 'mono' },
    console:  { accent: '#00FF66', link: '#4EE08A', soft: '0,255,102',  hot: '#00FF66', bubble: 'transparent', grad: null, font: 'mono', console: true },
    messenger: null
  };
  const SIZES = { small: 14, normal: 15, large: 17 };
  let style = 'hyper', size = 'normal';
  try { const saved = JSON.parse(localStorage.getItem('chats-look') || 'null'); if (saved) { if (saved.s in STYLES) style = saved.s; if (saved.z in SIZES) size = saved.z; } } catch (e) {}

  // Messenger paints your bubbles with atomic classes whose names change between releases: find them at runtime
  let sheetCount = -1, bubbleSels = [], incomingSels = [];
  function bubbleSelectors() {
    if (document.styleSheets.length === sheetCount) return bubbleSels;
    sheetCount = document.styleSheets.length; const out = new Set(), inc = new Set();
    for (const s of document.styleSheets) {
      let rules; try { rules = s.cssRules; } catch (e) { continue; }
      for (const r of rules) if (r.selectorText && r.style) {
        const bg = r.style.backgroundColor || '';
        if (/--chat-outgoing-message-bubble-background-color/.test(bg)) out.add(r.selectorText);
        else if (/--chat-incoming-message-bubble-background-color/.test(bg)) inc.add(r.selectorText);
      }
    }
    bubbleSels = [...out]; incomingSels = [...inc]; return bubbleSels;
  }

  // Console: every message becomes a line in a terminal session. Tag the bubbles and the rows that push yours to the right.
  const DATE = /^(Today|Yesterday|Mon|Tue|Wed|Thu|Fri|Sat|Sun|Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\b.*\d{1,2}:\d{2}|^\d{1,2}:\d{2}\s?(AM|PM)$/i;
  function tagLine(b, kind) {
    b.dataset.chatsMsg = kind;
    let e = b.parentElement;
    for (let i = 0; i < 12 && e && e.getAttribute('role') !== 'row' && e.getAttribute('role') !== 'grid'; i++, e = e.parentElement) {
      const cs = getComputedStyle(e);
      if (cs.flexDirection === 'row-reverse') e.dataset.chatsRev = '1';
      if (/end/.test(cs.alignItems)) e.dataset.chatsEnd = '1';
    }
  }
  function tagConsole() {
    const main = document.querySelector('[role=main]'); if (!main) return;
    bubbleSelectors();
    if (bubbleSels.length) for (const b of main.querySelectorAll(bubbleSels.join(','))) if (!b.dataset.chatsMsg) tagLine(b, 'out');
    if (incomingSels.length) for (const b of main.querySelectorAll(incomingSels.join(','))) if (!b.dataset.chatsMsg) tagLine(b, 'in');
    for (const sp of main.querySelectorAll('span:not([data-chats-sep])')) {
      if (sp.children.length || sp.closest('[data-chats-msg]')) continue;
      if (DATE.test(sp.textContent.trim())) sp.dataset.chatsSep = '1';
    }
    // the message bar: the strip that holds the box and its buttons
    const tb = main.querySelector('[role=textbox][contenteditable=true]');
    if (tb && !tb.closest('[data-chats-bar]')) {
      const mw = main.getBoundingClientRect().width; let e = tb, pill = null;
      for (let i = 0; i < 10 && e && e !== main; i++, e = e.parentElement) {
        const cs = getComputedStyle(e);
        if (!pill && parseFloat(cs.borderRadius) >= 12) pill = e;
        if (e.getBoundingClientRect().width > mw - 60 && e.querySelectorAll('[role=button]').length >= 2) {
          e.dataset.chatsBar = '1'; if (pill) pill.dataset.chatsInput = '1';
          for (const k of e.children) if (!k.contains(tb)) k.dataset.chatsTools = '1';
          break;
        }
      }
    }
  }
  let consoleObs = null, consoleTimer = 0;
  function watchConsole(on) {
    if (on && !consoleObs && document.body) {
      tagConsole();
      consoleObs = new MutationObserver(() => { clearTimeout(consoleTimer); consoleTimer = setTimeout(tagConsole, 150); });
      consoleObs.observe(document.body, { childList: true, subtree: true });
    } else if (!on && consoleObs) { consoleObs.disconnect(); consoleObs = null; }
  }
  function consoleCss() {
    const G = '#00FF66', BG = '#050806', DIM = '#6F8A7B';
    return '*{--messenger-card-background:' + BG + ' !important;--card-background:' + BG + ' !important;--surface-background:' + BG + ' !important;' +
      '--web-wash:#000 !important;--wash:#000 !important;--comment-background:#0B100D !important;--input-background:#0B100D !important;' +
      '--messenger-reply-background:#0B100D !important;--chat-incoming-message-bubble-background-color:transparent !important;' +
      '--chat-replied-message-background-color:transparent !important;--mwp-header-button-color:' + G + ' !important;' +
      '--chat-composer-button-color:' + G + ' !important;--chat-composer-caret-color:' + G + ' !important;--chat-composer-accent-color:' + G + ' !important;' +
      '--mwp-primary-theme-color:' + G + ' !important;--chat-outgoing-message-background-gradient:none !important;' +
      // the rest of what a Messenger chat theme can set (they differ per chat): all terminal colours
      '--mwp-header-background-color:' + BG + ' !important;--chat-composer-background-color:' + BG + ' !important;' +
      '--chat-composer-input-background-color:#0B100D !important;--chat-edit-message-overlay-color:' + BG + ' !important;' +
      '--mwp-message-row-background:' + BG + ' !important;--mwp-reply-background-color:transparent !important;' +
      '--reaction-pill-background-color:#0B100D !important;--reaction-pill-multireact-selected-color:' + G + ' !important;' +
      '--mwp-header-text-color:#D7E3DC !important;--mwp-subheader-text-color:' + DIM + ' !important;--chat-admin-text-color:' + DIM + ' !important;' +
      '--chat-message-text-color:#D7E3DC !important;--chat-incoming-message-text-color:#D7E3DC !important;' +
      '--chat-scrollbar-thumb-color:rgba(0,255,102,.35) !important;--chat-scrollbar-track-color:transparent !important;' +
      '--text-highlight:rgba(0,255,102,.3) !important;--secondary-button-background:rgba(255,255,255,.08) !important}' +
      // chats with a Messenger theme paint a gradient behind your bubbles: switch it off
      "[style*='--chat-outgoing-message-background-gradient'],[style*='--mwp-header-background-color'],[style*='--chat-composer-background-color']{background-image:none !important}" +
      '[data-chats-rev]{flex-direction:row !important}[data-chats-end]{align-items:flex-start !important}' +
      'html body [data-chats-msg]{background:none !important;border-radius:0 !important;padding:1px 0 !important;max-width:none !important}' +
      'html body [data-chats-msg],html body [data-chats-msg] *{line-height:1.5 !important}' +
      "html body [data-chats-msg=out],html body [data-chats-msg=out] *{color:" + G + " !important;text-shadow:0 0 6px rgba(0,255,102,.35)}" +
      'html body [data-chats-msg=in],html body [data-chats-msg=in] *{color:#D7E3DC !important}' +
      "[data-chats-msg] div[dir=auto]::before{font-weight:700}" +
      "[data-chats-msg=out] div[dir=auto]::before{content:'> ';color:" + G + "}" +
      "[data-chats-msg=in] div[dir=auto]::before{content:'< ';color:" + DIM + "}" +
      "html body [data-chats-sep]{color:" + DIM + " !important}[data-chats-sep]::before{content:'── '}[data-chats-sep]::after{content:' ──'}" +
      // call buttons take the header text colour in chats without a theme: make them green like the rest
      "html body [role=main] :is([aria-label^='Start a'],[aria-label*='call' i]) svg,html body [role=main] :is([aria-label^='Start a'],[aria-label*='call' i]) svg *{color:" + G + " !important;fill:" + G + " !important}" +
      // the message box is a shell prompt
      "[role=main] [role=textbox][contenteditable=true]+[aria-hidden=true]{display:none !important}" +
      "[role=main] [role=textbox][contenteditable=true]::before{content:'me@chats:~$\\00a0';float:left;color:" + G + ";font-weight:700}" +
      "html body [role=main] [role=textbox][contenteditable=true],html body [role=main] [role=textbox][contenteditable=true] *{color:" + G + " !important;caret-color:" + G + "}" +
      // bare prompt: no box, a thin line on top, the buttons slide in only when you hover the bar
      "html body [data-chats-bar]{padding:4px 0 !important;border-top:1px solid rgba(0,255,102,.16) !important;background:" + BG + " !important}" +
      'html body [data-chats-input]{background:transparent !important;border-radius:0 !important}' +
      '[data-chats-tools]{max-width:0 !important;overflow:hidden !important;opacity:0;transition:max-width .18s ease,opacity .18s ease}' +
      '[data-chats-bar]:hover [data-chats-tools]{max-width:260px !important;opacity:1}' +
      '[data-chats-input] [role=button]{opacity:0;transition:opacity .18s ease}[data-chats-bar]:hover [data-chats-input] [role=button]{opacity:1}' +
      // CRT scanlines over the chat
      "[role=main]::after{content:'';position:fixed;inset:0;pointer-events:none;z-index:2147483000;background:repeating-linear-gradient(0deg,rgba(0,0,0,.18) 0 1px,transparent 1px 3px)}";
  }
  function css() {
    let out = FOCUS_CSS;
    if (size !== 'normal') out += 'html{font-size:' + (16 * SIZES[size] / 15).toFixed(2) + 'px !important}';
    const t = STYLES[style]; if (!t) return out;
    const body = t.font === 'mono' ? MONO : SANS;
    let v = '';
    for (const k of ACCENT_VARS) v += k + ':' + t.accent + ' !important;';
    for (const k of LINK_VARS) v += k + ':' + t.link + ' !important;';
    v += '--primary-deemphasized-button-background:rgba(' + t.soft + ',.18) !important;--hosted-view-selected-state:rgba(' + t.soft + ',.1) !important;' +
         '--text-highlight:rgba(' + t.soft + ',.4) !important;--progress-ring-blue-background:rgba(' + t.soft + ',.2) !important;' +
         '--cursor:' + t.hot + ' !important;--story-unseen:' + t.hot + ' !important;' +
         '--chat-outgoing-message-bubble-background-color:' + t.bubble + ' !important;--chat-incoming-message-bubble-background-color:#1B1E24 !important;' +
         '--chat-bubble-border-radius:14px !important;';
    for (const k of ['--font-family-segoe', '--font-family-default', '--font-family-system-fds', '--font-family-apple']) v += k + ':' + body + ' !important;';
    out += FACES + '*{' + v + '}';
    out += 'body,body *:not(svg):not(svg *){font-family:' + body + ' !important}';
    if (t.font === 'mono') out += 'body{letter-spacing:-.2px}';
    // names, titles and times in mono: the terminal touch
    out += "html body :is(h1,h2,h3,[role=heading]),html body :is(h1,h2,h3,[role=heading]) *," +
           "html body [role=navigation] a[href*='/t/'] div>span[dir=auto],html body [role=navigation] a[href*='/t/'] div>span[dir=auto] *," +
           'html body abbr,html body abbr *{font-family:' + MONO + ' !important;letter-spacing:-.3px}';
    if (t.console) out += consoleCss();
    if (t.grad) {
      const sels = bubbleSelectors();
      // fixed to the window: the colour follows where a bubble is on screen (blue at the top, red at the bottom).
      // Safari/WebKit (the Mac app) repaints every fixed background on each scroll frame and lags, so there each bubble gets its own gradient.
      const fixed = !(window.webkit && window.webkit.messageHandlers);
      if (sels.length) out += sels.join(',') + '{background-image:' + t.grad + ' !important;' +
        (fixed ? 'background-attachment:fixed !important;background-size:100vw 100vh !important}' : 'background-attachment:scroll !important}');
    }
    return out;
  }
  // Focus: with a chat open the chat list shrinks to a strip of pictures; hover the strip to slide the full list out
  // the chat list is found once per chat by JS and tagged; the CSS only uses the tag
  // (a CSS :has() here made Safari/WebKit re-check the whole page on every new message while scrolling)
  const NAV = "[role=navigation]:has(a[href*='/t/'])", NAVT = '[data-chats-nav]';
  const FOCUS_CSS =
    'html.chats-focus ' + NAVT + '{flex:0 0 80px !important;width:80px !important;min-width:80px !important;overflow:visible !important;z-index:20}' +
    'html.chats-focus ' + NAVT + '>*{width:360px !important;min-width:360px !important;clip-path:inset(0 280px 0 0);transition:clip-path .16s ease,box-shadow .16s ease}' +
    'html.chats-focus ' + NAVT + ':hover>*{clip-path:inset(0 -40px 0 0);box-shadow:14px 0 32px rgba(0,0,0,.6);transition-delay:.12s}' +
    'html.chats-focus ' + NAVT + ':not(:hover) [data-chats-navhead]{opacity:0}html.chats-focus [data-chats-navhead]{transition:opacity .16s ease}';
  let navDone = null;
  function tagNavHead() {
    const nav = document.querySelector(NAV); if (!nav || (nav === navDone && nav.querySelector('[data-chats-navhead]'))) return;
    if (navDone && navDone !== nav) navDone.removeAttribute('data-chats-nav');
    nav.setAttribute('data-chats-nav', ''); navDone = nav;
    const link = [...nav.querySelectorAll("a[href*='/t/']")].find(a => /\/t\/[\w.-]*\d/.test(a.getAttribute('href') || '')); if (!link) return;
    let e = link; while (e && e.parentElement && e.parentElement !== nav) { const p = e.parentElement; for (const sib of p.children) { if (sib === e) break; sib.dataset.chatsNavhead = '1'; } e = p; }
  }
  // cheap check every 400 ms: only touches the page when the chat or the window size changed (old Macs felt every scan)
  let focusKey = '';
  function syncFocus() {
    const on = /\/t\//.test(location.pathname) && innerWidth >= 560;
    const key = on + location.pathname;
    if (key === focusKey && (!on || (navDone && navDone.isConnected))) return;
    focusKey = key;
    document.documentElement.classList.toggle('chats-focus', on); if (on) tagNavHead();
  }
  setInterval(syncFocus, 400);

  const st = document.createElement('style'); st.id = 'chats-theme';
  let last = null;
  function render() {
    const c = css(); if (c !== last) { st.textContent = c; last = c; }
    watchConsole(!!(STYLES[style] && STYLES[style].console));
    if (document.head && st.parentNode !== document.head) document.head.appendChild(st);
  }
  window.__chatsTheme = function (s, z) {
    if (s in STYLES) style = s; if (z in SIZES) size = z;
    try { localStorage.setItem('chats-look', JSON.stringify({ s: style, z: size })); } catch (e) {}
    render();
  };
  const start = () => {
    render(); let timer = 0;
    new MutationObserver(() => { clearTimeout(timer); timer = setTimeout(render, 250); }).observe(document.head, { childList: true });
  };
  if (document.head) start(); else document.addEventListener('DOMContentLoaded', start);
})();
