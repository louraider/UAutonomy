// Найближчі укриття: координати лишаються в браузері, нікуди не надсилаються.
(function () {
  var btn = document.getElementById('find'), status = document.getElementById('near-status');
  var list = document.getElementById('near-list'), data = null, here = null;
  var SHELTER_KINDS = null, MAX_KM = 30;

  function say(t) { status.textContent = t; }
  function dist(lat1, lon1, lat2, lon2) {
    var r = Math.PI / 180, dLat = (lat2 - lat1) * r, dLon = (lon2 - lon1) * r;
    var x = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
      Math.cos(lat1 * r) * Math.cos(lat2 * r) * Math.sin(dLon / 2) * Math.sin(dLon / 2);
    return 12742000 * Math.asin(Math.sqrt(x));
  }
  function fmt(m) { return m < 1000 ? Math.round(m / 10) * 10 + ' м' : (m / 1000).toFixed(m < 10000 ? 1 : 0).replace('.', ',') + ' км'; }
  function cat() { var c = document.querySelector('input[name=cat]:checked'); return c ? c.value : 'all'; }
  function el(tag, cls, text) { var x = document.createElement(tag); if (cls) x.className = cls; if (text) x.textContent = text; return x; }

  function render() {
    if (!data || !here) return;
    var want = cat(), rows = [];
    data.items.forEach(function (it) {
      var shelter = SHELTER_KINDS[it[2]];
      if (want === 'shelter' && !shelter) return;
      if (want === 'resilience' && shelter) return;
      rows.push([dist(here[0], here[1], it[0], it[1]), it]);
    });
    rows.sort(function (a, b) { return a[0] - b[0]; });
    rows = rows.filter(function (r) { return r[0] <= MAX_KM * 1000; }).slice(0, 10);
    list.textContent = '';
    if (!rows.length) {
      say('У межах ' + MAX_KM + ' км у наших даних нічого немає. Громада могла не опублікувати координати: питайте в місцевій раді.');
      return;
    }
    say('Найближчі ' + rows.length + ' за прямою відстанню. Справжній шлях довший.');
    rows.forEach(function (r) {
      var it = r[1], li = el('li');
      var head = el('p', 'near-head');
      head.appendChild(el('strong', null, data.kinds[it[2]]));
      head.appendChild(document.createTextNode(' · ' + fmt(r[0])));
      li.appendChild(head);
      if (it[3]) li.appendChild(el('p', null, it[3]));
      if (it[4]) li.appendChild(el('p', null, it[4]));
      var extra = [it[5], it[6]].filter(Boolean).join('; ');
      if (extra) li.appendChild(el('p', 'near-note', extra));
      var src = el('p', 'near-note');
      var a = el('a', null, 'На карті');
      a.href = 'https://www.openstreetmap.org/?mlat=' + it[0] + '&mlon=' + it[1] + '#map=18/' + it[0] + '/' + it[1];
      a.rel = 'noopener';
      src.appendChild(a);
      src.appendChild(document.createTextNode(' · Дані: ' + data.sources[it[7]]));
      li.appendChild(src);
      list.appendChild(li);
    });
  }

  function load() {
    if (data) return Promise.resolve();
    say('Завантажуємо список точок…');
    return fetch('/data/ukryttia.json').then(function (r) {
      if (!r.ok) throw new Error(r.status);
      return r.json();
    }).then(function (d) {
      data = d;
      SHELTER_KINDS = d.kinds.map(function (k) { return k !== 'Пункт незламності' && k !== 'Пункт обігріву'; });
    });
  }

  btn.addEventListener('click', function () {
    if (!navigator.geolocation) { say('Браузер не вміє визначати місце. Спробуйте інший браузер або телефон.'); return; }
    btn.disabled = true;
    load().then(function () {
      say('Визначаємо, де ви…');
      navigator.geolocation.getCurrentPosition(function (pos) {
        here = [pos.coords.latitude, pos.coords.longitude];
        btn.disabled = false;
        render();
      }, function (err) {
        btn.disabled = false;
        say(err.code === 1
          ? 'Браузер не дав доступу до місця. Дозвольте геолокацію для uautonomy.app у налаштуваннях і спробуйте ще раз.'
          : 'Не вдалося визначити місце. Увімкніть геолокацію на телефоні й спробуйте ще раз.');
      }, { enableHighAccuracy: true, timeout: 20000, maximumAge: 60000 });
    }).catch(function () {
      btn.disabled = false;
      say('Не вдалося завантажити список. Перевірте інтернет і спробуйте ще раз.');
    });
  });
  document.querySelectorAll('input[name=cat]').forEach(function (r) { r.addEventListener('change', render); });
})();
