// AdsBlocker — anti-bannières cookies pour le navigateur intégré.
// Refuse automatiquement quand un bouton "tout refuser" existe, sinon masque
// la bannière et rétablit le défilement. Volontairement prudent.
(function () {
  'use strict';
  if (window.__adsblockerCookieZapper) return;
  window.__adsblockerCookieZapper = true;

  var REJECT_TEXT = /^(tout refuser|refuser tout|refuser(?! .*param)|reject all|decline all|deny all|only necessary|necessary only|continue without accepting|continuer sans accepter|ablehnen|alle ablehnen|rechazar todo|rifiuta tutto)/i;

  // CMP connus : on tente leur API "refuser".
  function callCmpApis() {
    try { if (window.__cmp) window.__cmp('rejectAll'); } catch (e) {}
    try {
      if (window.__tcfapi) {
        window.__tcfapi('getTCData', 2, function (d, ok) {});
      }
    } catch (e) {}
    try {
      if (window.Didomi && Didomi.setUserDisagreeToAll) Didomi.setUserDisagreeToAll();
    } catch (e) {}
    try {
      if (window.OneTrust && OneTrust.RejectAll) OneTrust.RejectAll();
    } catch (e) {}
    try {
      if (window.Cookiebot && window.Cookiebot.decline) window.Cookiebot.decline();
    } catch (e) {}
  }

  function clickReject() {
    var nodes = document.querySelectorAll(
      'button, a[role="button"], [role="button"], input[type="button"], input[type="submit"]'
    );
    for (var i = 0; i < nodes.length; i++) {
      var el = nodes[i];
      var label = (el.innerText || el.value || el.getAttribute('aria-label') || '').trim();
      if (label && REJECT_TEXT.test(label)) {
        el.click();
        return true;
      }
    }
    return false;
  }

  var BANNER_SELECTORS = [
    '#onetrust-banner-sdk', '#onetrust-consent-sdk',
    '#CybotCookiebotDialog', '#cookiebot',
    '#didomi-host', '.didomi-popup-container',
    '.qc-cmp2-container', '#qc-cmp2-container',
    '.fc-consent-root', '.cookie-consent', '.cookie-banner',
    '.cookie-notice', '#cookie-notice', '#cookie-law-info-bar',
    '[class*="cookie"][class*="banner"]', '[id*="cookie"][id*="banner"]',
    '[class*="consent"][class*="banner"]', '[aria-label*="cookie" i]'
  ];

  function hideBanners() {
    BANNER_SELECTORS.forEach(function (sel) {
      try {
        document.querySelectorAll(sel).forEach(function (n) {
          n.style.setProperty('display', 'none', 'important');
        });
      } catch (e) {}
    });
    // Rétablit le scroll souvent bloqué par les overlays.
    document.documentElement.style.removeProperty('overflow');
    if (document.body) {
      document.body.style.removeProperty('overflow');
      document.body.style.removeProperty('position');
    }
  }

  function run() {
    callCmpApis();
    if (!clickReject()) hideBanners();
  }

  run();
  var tries = 0;
  var iv = setInterval(function () {
    run();
    if (++tries > 10) clearInterval(iv);
  }, 700);

  new MutationObserver(function () { run(); })
    .observe(document.documentElement, { childList: true, subtree: true });
})();
