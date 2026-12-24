// Найближчі укриття: координати лишаються в браузері, нікуди не надсилаються.
(function () {
  var btn = document.getElementById('find'), status = document.getElementById('near-status');
  var list = document.getElementById('near-list'), data = null, here = null;
  var SHELTER_KINDS = null, MAX_KM = 30, WALK_KM = 3;
  // Сторінка є українською і англійською (/en/shelters-nearby); дані й
  // адреси лишаються українськими, перекладаємо лише інтерфейс і види точок.
  var EN = document.documentElement.lang === 'en';
  function tr(uk, en) { return EN ? en : uk; }
  var KIND_EN = {
    'Найпростіше укриття': 'Basic shelter', 'Пункт обігріву': 'Heating point',
    'Протирадіаційне укриття': 'Anti-radiation shelter', 'Споруда подвійного призначення': 'Dual-use structure',
    'Сховище': 'Blast shelter', 'Пункт незламності': 'Invincibility point', 'Укриття': 'Shelter',
    'Станція метро': 'Metro station'
  };
  function kind(i) { var k = data.kinds[i]; return EN && KIND_EN[k] ? KIND_EN[k] : k; }
  // Коли поруч чи в місті нічого немає, дрібного сірого рядка замало: під ним
  // показуємо помітний блок з тим, що робити далі.
  var box = document.createElement('div');
  box.className = 'warn';
  box.setAttribute('role', 'status');
  box.hidden = true;
  status.after(box);

  function say(t) { status.textContent = t; box.hidden = true; }
  function gap(status, title, city) {
    say(status);
    box.textContent = '';
    var p = el('p');
    p.appendChild(el('strong', null, title));
    p.appendChild(document.createTextNode(tr(
      ' Це не означає, що укриттів там немає: просто їх немає у відкритих даних, які ми можемо додати.',
      ' It does not mean there are no shelters: they are just not in the open data we are able to add.')));
    box.appendChild(p);
    p = el('p', null, tr('Шукайте на офіційній мапі: ', 'Look on the official map: '));
    if (city && city.official) {
      p.appendChild(link(city.official, tr(city.uk + ', міська рада', city.en + ' city council')));
      p.appendChild(document.createTextNode(tr(' або ', ' or ')));
    }
    p.appendChild(link(window.shelterSearch.dsns, tr('укриття всієї України, ДСНС', 'shelters across Ukraine, State Emergency Service')));
    p.appendChild(document.createTextNode(tr('. Зробіть це заздалегідь: для цих мап потрібен інтернет.',
      '. Do it in advance: these maps need the internet.')));
    box.appendChild(p);
    p = el('p', null, tr('Якщо тривога вже триває, а укриття поруч ви не знаєте: ',
      'If an alert is on and you know no shelter nearby: '));
    var a = el('a', null, tr('правило двох стін', 'the two-wall rule'));
    a.href = tr('/kartky/pravylo-dvokh-stin', '/en/cards/rule-of-two-walls');
    p.appendChild(a);
    p.appendChild(document.createTextNode('.'));
    box.appendChild(p);
    box.hidden = false;
    // На телефоні блок опиняється під формою, за краєм екрана.
    box.scrollIntoView({ block: 'nearest' });
  }
  // Одеса, Миколаїв: на карті знайшлася лише частина адрес з переліку міста.
  function partial(city) {
    if (!city || !city.official) return;
    status.appendChild(document.createTextNode(tr(' У нас є не всі укриття міста, решту шукайте на ',
      ' We do not have all the shelters in this city; look for the rest on the ')));
    status.appendChild(link(city.official, tr('мапі міської ради', 'city council map')));
    status.appendChild(document.createTextNode('.'));
  }
  function link(href, text) { var a = el('a', null, text); a.href = href; a.rel = 'noopener'; return a; }
  function dist(lat1, lon1, lat2, lon2) {
    var r = Math.PI / 180, dLat = (lat2 - lat1) * r, dLon = (lon2 - lon1) * r;
    var x = Math.sin(dLat / 2) * Math.sin(dLat / 2) +
      Math.cos(lat1 * r) * Math.cos(lat2 * r) * Math.sin(dLon / 2) * Math.sin(dLon / 2);
    return 12742000 * Math.asin(Math.sqrt(x));
  }
  function fmt(m) {
    if (m < 1000) return Math.round(m / 10) * 10 + tr(' м', ' m');
    var km = (m / 1000).toFixed(m < 10000 ? 1 : 0);
    return EN ? km + ' km' : km.replace('.', ',') + ' км';
  }
  function cat() { var c = document.querySelector('input[name=cat]:checked'); return c ? c.value : 'all'; }
  function el(tag, cls, text) { var x = document.createElement(tag); if (cls) x.className = cls; if (text) x.textContent = text; return x; }

  // Режим списку: найближчі до вас (geo) або знайдені за адресою (query).
  var mode = null, query = '';

  function item(it, meters, n) {
    var li = el('li');
    var head = el('p', 'near-head');
    head.appendChild(el('span', 'near-n' + (SHELTER_KINDS[it[2]] ? '' : ' res'), String(n)));
    head.appendChild(el('strong', null, kind(it[2])));
    if (meters != null) head.appendChild(document.createTextNode(' · ' + fmt(meters)));
    li.appendChild(head);
    if (it[3]) li.appendChild(el('p', null, it[3]));
    if (it[4]) li.appendChild(el('p', null, it[4]));
    var extra = [it[5], it[6]].filter(Boolean).join('; ');
    if (restricted(it)) li.appendChild(el('p', 'near-limit', tr('Відкрите не для всіх: можуть не впустити.', 'Not open to everyone: you may not be let in.')));
    if (extra) li.appendChild(el('p', 'near-note', extra));
    var src = el('p', 'near-note');
    var a = el('a', null, tr('На карті', 'On the map'));
    a.href = 'https://www.openstreetmap.org/?mlat=' + it[0] + '&mlon=' + it[1] + '#map=18/' + it[0] + '/' + it[1];
    a.rel = 'noopener';
    src.appendChild(a);
    src.appendChild(document.createTextNode(tr(' · Дані: ', ' · Data: ') + data.sources[it[7]]));
    li.appendChild(src);
    return li;
  }

  // «лише для учасників освітнього процесу»: туди пустять не всіх.
  function restricted(it) { return (it[6] || '').indexOf('лише для') >= 0; }

  // Місце не визначилося: старий список показував би укриття біля колишньої
  // точки. Знайдене за адресою лишаємо.
  function forgetHere() {
    here = null;
    if (mode === 'geo') { mode = null; list.textContent = ''; hideMap(); }
  }

  function wanted(it) {
    var want = cat(), shelter = SHELTER_KINDS[it[2]];
    if (want === 'shelter' && !shelter) return false;
    if (want === 'resilience' && shelter) return false;
    return true;
  }

  function renderNear() {
    var rows = [];
    data.items.forEach(function (it) {
      if (wanted(it)) rows.push([dist(here[0], here[1], it[0], it[1]), it]);
    });
    rows.sort(function (a, b) { return a[0] - b[0]; });
    rows = rows.filter(function (r) { return r[0] <= MAX_KM * 1000; });
    // Як у застосунку: спершу відкриті для всіх, а найближче «лише для…»
    // додаємо в кінець, з приміткою, щоб воно не займало місця відкритих.
    var open = rows.filter(function (r) { return !restricted(r[1]); }).slice(0, 10);
    var closed = rows.filter(function (r) { return restricted(r[1]); })[0];
    rows = closed && (open.length < 10 || closed[0] < open[open.length - 1][0]) ? open.concat([closed]) : open;
    list.textContent = '';
    if (!rows.length) {
      hideMap();
      gap('', tr('У межах ' + MAX_KM + ' км від вас у наших даних нічого немає.',
        'Our data has nothing within ' + MAX_KM + ' km of you.'));
      return;
    }
    var status = tr('Найближчі ' + rows.length + ' за прямою відстанню. Справжній шлях довший.',
      'The nearest ' + rows.length + ' in a straight line. The real route is longer.');
    var nearest = Math.min.apply(null, rows.map(function (r) { return r[0]; }));
    // За кілька кілометрів під час тривоги не дійти, а ближче укриття
    // найчастіше є, просто його немає в даних.
    if (nearest > WALK_KM * 1000) {
      gap(status, tr('Найближча точка в наших даних аж за ' + fmt(nearest) + '.',
        'The nearest point in our data is ' + fmt(nearest) + ' away.'));
    } else say(status);
    rows.forEach(function (r, i) { list.appendChild(item(r[1], r[0], i + 1)); });
    showMap(rows);
  }

  var SHOW = 20;
  function renderQuery() {
    var res = window.shelterSearch.find(data, query, wanted), city = res.city, found = res.items;
    list.textContent = '';
    if (!city && !res.words.length) { hideMap(); say(tr('Введіть місто й вулицю, наприклад: Львів, Городоцька.', 'Enter a city and street, for example: Lviv, Horodotska.')); return; }
    if (city && !res.inCity) {
      hideMap();
      gap('', tr(city.uk + ': у наших даних немає ' + (cat() === 'resilience' ? 'пунктів незламності й обігріву' : cat() === 'shelter' ? 'укриттів' : 'ні укриттів, ні пунктів незламності') + ' цього міста.',
        city.en + ': our data has no ' + (cat() === 'resilience' ? 'invincibility or heating points' : cat() === 'shelter' ? 'shelters' : 'shelters or invincibility points') + ' in this city.'), city);
      return;
    }
    if (!found.length) {
      hideMap();
      say(city
        ? tr(city.uk + ': за словами «' + res.words.join(' ') + '» нічого не знайшлося. Точок у цьому місті в наших даних: ' +
            res.inCity + '. Перевірте назву вулиці або введіть лише місто.',
            city.en + ': nothing found for “' + res.words.join(' ') + '”. Points in this city in our data: ' + res.inCity +
            '. Addresses are in Ukrainian: try the street name in Ukrainian or just the city.')
        : tr('За запитом «' + query.trim() + '» нічого не знайшлося. Спробуйте лише назву вулиці або міста. ' +
            'Громада могла не опублікувати дані: питайте в місцевій раді.',
            'Nothing found for “' + query.trim() + '”. Addresses are in Ukrainian: try the street name in Ukrainian, ' +
            'or use “Find the nearest”. The community may not have published data: ask the local council.'));
      partial(city);
      return;
    }
    // Лише назва міста: спершу ближчі до центру, а не за абеткою вулиць.
    var fromCentre = !here && city && !res.words.length;
    var rows = found.map(function (it) { return [here ? dist(here[0], here[1], it[0], it[1]) : null, it]; });
    if (here) rows.sort(function (a, b) { return a[0] - b[0]; });
    else if (fromCentre) rows.sort(function (a, b) {
      return window.shelterSearch.km(city.lat, city.lon, a[1][0], a[1][1]) - window.shelterSearch.km(city.lat, city.lon, b[1][0], b[1][1]);
    });
    else rows.sort(function (a, b) { return (a[1][4] || '').localeCompare(b[1][4] || '', 'uk', { numeric: true }); });
    var shown = rows.slice(0, SHOW);
    say(found.length > SHOW
      ? fromCentre
        ? tr(city.uk + ': знайдено ' + found.length + ', показано ' + SHOW + ' найближчих до центру. Додайте вулицю, щоб звузити.',
          city.en + ': found ' + found.length + ', showing the ' + SHOW + ' nearest to the centre. Add a street to narrow it down.')
        : tr('Знайдено ' + found.length + ', показано перші ' + SHOW + '. Додайте номер будинку чи назву міста, щоб звузити.',
        'Found ' + found.length + ', showing the first ' + SHOW + '. Add a house number or a city to narrow it down.')
      : tr('Знайдено ' + found.length + '.', 'Found ' + found.length + '.'));
    partial(city);
    shown.forEach(function (r, i) { list.appendChild(item(r[1], r[0], i + 1)); });
    showMap(shown);
  }

  // Карта: Leaflet і плитки OpenStreetMap вантажимо лише тоді, коли є що
  // показати, тобто після пошуку. Номери на карті збігаються з номерами в списку.
  var mapEl = document.getElementById('near-map'), map = null, pins = null, leaflet = null;
  function loadLeaflet() {
    if (leaflet) return leaflet;
    leaflet = new Promise(function (ok, fail) {
      var css = document.createElement('link');
      css.rel = 'stylesheet'; css.href = '/vendor/leaflet/leaflet.css';
      document.head.appendChild(css);
      var js = document.createElement('script');
      js.src = '/vendor/leaflet/leaflet.js';
      js.onload = function () { ok(window.L); };
      js.onerror = function () { leaflet = null; fail(new Error('leaflet')); };
      document.head.appendChild(js);
    });
    return leaflet;
  }
  function hideMap() { if (mapEl) mapEl.hidden = true; }
  function showMap(rows) {
    if (!mapEl || !rows.length) { hideMap(); return; }
    loadLeaflet().then(function (L) {
      mapEl.hidden = false;
      if (!map) {
        map = L.map(mapEl, { scrollWheelZoom: false });
        L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
          maxZoom: 19,
          attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
        }).addTo(map);
        pins = L.layerGroup().addTo(map);
      }
      pins.clearLayers();
      var pts = [];
      rows.forEach(function (r, i) {
        var it = r[1], p = [it[0], it[1]];
        pts.push(p);
        var icon = L.divIcon({
          className: 'near-pin' + (SHELTER_KINDS[it[2]] ? '' : ' res'),
          html: String(i + 1), iconSize: [28, 28], iconAnchor: [14, 14]
        });
        var pop = el('div');
        pop.appendChild(el('strong', null, (i + 1) + '. ' + kind(it[2])));
        if (it[3]) pop.appendChild(el('div', null, it[3]));
        if (it[4]) pop.appendChild(el('div', null, it[4]));
        L.marker(p, { icon: icon, title: (i + 1) + '. ' + kind(it[2]) }).bindPopup(pop).addTo(pins);
      });
      if (here) {
        pts.push(here);
        L.circleMarker(here, { radius: 8, color: '#FFFFFF', weight: 3, fillColor: '#1F4FD1', fillOpacity: 1 })
          .bindPopup(el('div', null, tr('Ви тут', 'You are here'))).addTo(pins);
      }
      map.invalidateSize();
      if (pts.length === 1) map.setView(pts[0], 16);
      else map.fitBounds(pts, { padding: [24, 24], maxZoom: 16 });
    }).catch(hideMap);
  }

  function render() {
    if (!data) return;
    if (mode === 'query') renderQuery();
    else if (mode === 'geo' && here) renderNear();
  }

  function load() {
    if (data) return Promise.resolve();
    say(tr('Завантажуємо список точок…', 'Loading the list…'));
    return fetch('/data/ukryttia.json').then(function (r) {
      if (!r.ok) throw new Error(r.status);
      return r.json();
    }).then(function (d) {
      data = d;
      SHELTER_KINDS = d.kinds.map(function (k) { return k !== 'Пункт незламності' && k !== 'Пункт обігріву'; });
    });
  }

  btn.addEventListener('click', function () {
    if (!navigator.geolocation) { say(tr('Браузер не вміє визначати місце. Спробуйте інший браузер або телефон.', 'This browser cannot detect your location. Try another browser or a phone.')); return; }
    btn.disabled = true;
    load().then(function () {
      say(tr('Визначаємо, де ви…', 'Finding where you are…'));
      navigator.geolocation.getCurrentPosition(function (pos) {
        here = [pos.coords.latitude, pos.coords.longitude];
        mode = 'geo';
        btn.disabled = false;
        render();
      }, function (err) {
        btn.disabled = false;
        forgetHere();
        say(err.code === 1
          ? tr('Браузер не дав доступу до місця. Дозвольте геолокацію для uautonomy.app у налаштуваннях і спробуйте ще раз.',
            'The browser did not allow access to your location. Allow location for uautonomy.app in the settings and try again.')
          : tr('Не вдалося визначити місце. Увімкніть геолокацію на телефоні й спробуйте ще раз.',
            'Could not detect your location. Turn on location on your phone and try again.'));
      }, { enableHighAccuracy: true, timeout: 20000, maximumAge: 60000 });
    }).catch(function () {
      btn.disabled = false;
      say(tr('Не вдалося завантажити список. Перевірте інтернет і спробуйте ще раз.', 'Could not load the list. Check the internet connection and try again.'));
    });
  });
  document.querySelectorAll('input[name=cat]').forEach(function (r) { r.addEventListener('change', render); });

  var q = document.getElementById('near-q'), go = document.getElementById('near-go');
  function search() {
    query = q.value;
    mode = 'query';
    go.disabled = true;
    load().then(function () { go.disabled = false; render(); }).catch(function () {
      go.disabled = false;
      say(tr('Не вдалося завантажити список. Перевірте інтернет і спробуйте ще раз.', 'Could not load the list. Check the internet connection and try again.'));
    });
  }
  go.addEventListener('click', search);
  q.addEventListener('keydown', function (ev) { if (ev.key === 'Enter') { ev.preventDefault(); search(); } });
})();
