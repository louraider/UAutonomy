// Мова сайту. Хто вперше відкрив українську сторінку з браузером не
// українською (і не російською чи білоруською), бачить англійську пару
// сторінки. Вибір людини (посилання EN / УКР) запам'ятовуємо, і далі
// сайт відкривається тією мовою. Пошукових роботів не перенаправляємо:
// кожна мовна версія має свою адресу й hreflang-посилання.
(function () {
  var here = document.documentElement.lang === 'en' ? 'en' : 'uk';
  var other = here === 'en' ? 'uk' : 'en';
  document.addEventListener('click', function (e) {
    var a = e.target && e.target.closest ? e.target.closest('a[data-lang]') : null;
    if (!a) return;
    try { localStorage.setItem('lang', a.getAttribute('data-lang')); } catch (_) {}
  });
  var alt = document.querySelector('link[rel="alternate"][hreflang="' + other + '"]');
  if (!alt) return;
  var want = null;
  try { want = localStorage.getItem('lang'); } catch (_) {}
  if (want !== 'uk' && want !== 'en') {
    // Без вибору перенаправляємо лише з української: хто відкрив
    // англійську сторінку, той її і шукав.
    if (here !== 'uk') return;
    var ua = navigator.userAgent || '';
    if (navigator.webdriver || /bot|crawl|spider|slurp|preview|lighthouse|headless/i.test(ua)) return;
    var langs = navigator.languages && navigator.languages.length
      ? navigator.languages : [navigator.language || ''];
    if (!langs[0]) return;
    for (var i = 0; i < langs.length; i++) {
      if (/^(uk|ru|be)(\b|-|_|$)/i.test(langs[i])) return;
    }
    want = 'en';
  }
  if (want === here) return;
  var to;
  try { to = new URL(alt.href).pathname; } catch (_) { return; }
  location.replace(to + location.search + location.hash);
})();
