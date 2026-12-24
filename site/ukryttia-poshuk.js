// Пошук укриттів за адресою для /ukryttia-poruch і /en/shelters-nearby.
// Окремо від сторінки, щоб перевіряти його без браузера
// (tools/site/tests/shelter-search.test.mjs).
(function (root) {
  // Міста шукаємо за відстанню до центру, а не за текстом адреси: у половині
  // записів міста немає («вул. Городоцька, 36»), а «Харків» знаходив
  // «вул. Харківська» у Львові. Поля: назва, англійська назва, широта,
  // довгота, радіус у км, інші написання (зокрема російські й відмінки).
  var CITIES = [
    ['Київ', 'Kyiv', 50.45, 30.523, 18, 'києві києва киев киеве киева kiev'],
    ['Харків', 'Kharkiv', 49.993, 36.231, 15, 'харкові харкова харьков харькове kharkov'],
    ['Одеса', 'Odesa', 46.482, 30.724, 13, 'одесі одеси одесса одессе odessa'],
    ['Дніпро', 'Dnipro', 48.465, 35.046, 15, 'дніпрі днепр днепре дніпропетровськ dnepr'],
    ['Запоріжжя', 'Zaporizhzhia', 47.838, 35.139, 14, 'запоріжжі запорожье zaporizhia zaporozhye'],
    ['Львів', 'Lviv', 49.842, 24.032, 10, 'львові львова львов львове lvov'],
    ['Кривий Ріг', 'Kryvyi Rih', 47.91, 33.392, 20, 'кривому розі кривой рог krivoy rog'],
    ['Миколаїв', 'Mykolaiv', 46.975, 31.995, 12, 'миколаєві николаев николаеве mykolayiv nikolaev'],
    ['Херсон', 'Kherson', 46.636, 32.617, 10, 'херсоні херсоне'],
    ['Вінниця', 'Vinnytsia', 49.233, 28.468, 10, 'вінниці винница виннице vinnytsya'],
    ['Чернігів', 'Chernihiv', 51.494, 31.295, 9, 'чернігові чернигов чернигове chernigov'],
    ['Полтава', 'Poltava', 49.588, 34.551, 9, 'полтаві полтаве'],
    ['Черкаси', 'Cherkasy', 49.444, 32.06, 9, 'черкасах черкассы черкассах'],
    ['Хмельницький', 'Khmelnytskyi', 49.422, 26.987, 9, 'хмельницькому хмельницкий khmelnytsky'],
    ['Чернівці', 'Chernivtsi', 48.292, 25.935, 9, 'чернівцях черновцы черновцах'],
    ['Житомир', 'Zhytomyr', 50.255, 28.659, 9, 'житомирі житомире'],
    ['Суми', 'Sumy', 50.907, 34.799, 9, 'сумах сумы'],
    ['Рівне', 'Rivne', 50.62, 26.252, 8, 'рівному ровно'],
    ['Івано-Франківськ', 'Ivano-Frankivsk', 48.922, 24.711, 8,
      'івано-франківську ивано-франковск ивано-франковске франківськ'],
    ['Кропивницький', 'Kropyvnytskyi', 48.508, 32.262, 10, 'кропивницькому кропивницкий кіровоград кировоград'],
    ['Тернопіль', 'Ternopil', 49.553, 25.595, 7, 'тернополі тернополь тернополе'],
    ['Луцьк', 'Lutsk', 50.747, 25.325, 8, 'луцьку луцк луцке'],
    ['Ужгород', 'Uzhhorod', 48.621, 22.288, 7, 'ужгороді ужгороде uzhgorod'],
    ['Кременчук', 'Kremenchuk', 49.066, 33.42, 10, 'кременчуці кременчуг'],
    ['Біла Церква', 'Bila Tserkva', 49.796, 30.131, 7, 'білій церкві белая церковь'],
    ["Кам'янське", 'Kamianske', 48.511, 34.602, 11, "кам'янському каменское"],
    ["Кам'янець-Подільський", 'Kamianets-Podilskyi', 48.683, 26.585, 6, 'каменец-подольский'],
    ['Краматорськ', 'Kramatorsk', 48.739, 37.584, 9, 'краматорську краматорск'],
    ["Слов'янськ", 'Sloviansk', 48.853, 37.606, 7, "слов'янську славянск"],
    ['Нікополь', 'Nikopol', 47.567, 34.395, 4, 'нікополі никополь'],
    ['Павлоград', 'Pavlohrad', 48.534, 35.871, 4, 'павлограді'],
    ['Бровари', 'Brovary', 50.511, 30.79, 3, 'броварах бровары'],
    ['Бориспіль', 'Boryspil', 50.353, 30.957, 6, 'борисполі борисполь'],
    ['Ірпінь', 'Irpin', 50.521, 30.25, 2.5, 'ірпені ирпень'],
    ['Умань', 'Uman', 48.748, 30.221, 6, 'умані'],
    ['Мукачево', 'Mukachevo', 48.441, 22.718, 6, 'мукачеві'],
    ['Конотоп', 'Konotop', 51.24, 33.203, 7, 'конотопі'],
    ['Шостка', 'Shostka', 51.863, 33.47, 6, 'шостці'],
    ['Ізмаїл', 'Izmail', 45.35, 28.837, 7, 'ізмаїлі измаил']
  ];

  // Куди вести, коли точок міста в наших даних немає або їх замало. Мапа ДСНС
  // показує всю країну, але відкритого набору з неї немає, тому лише посилання.
  // Адреси перевірено 24.12.2026.
  var DSNS = 'https://shelters.dsns.gov.ua/';
  var OFFICIAL = {
    'Харків': 'https://smart.khmr.gov.ua/opendataportal',
    'Одеса': 'https://omr.gov.ua/ua/citizens/map-shelter/',
    'Запоріжжя': 'https://ukryttya.zp.gov.ua/',
    'Миколаїв': 'https://mkrada.gov.ua/shelters/',
    'Суми': 'https://smr.gov.ua/uk/dovidka/naselenniu-pry-vynyknenni-nadzvychainykh-sytuatsii/' +
      '24854-zakhisni-sporudi-ta-ukrittya-na-teritoriji-m-sumi.html'
  };

  // Слова, які нічого не звужують: «вул. Городоцька» шукаємо як «городоцька».
  var STOP = {};
  ('вул вулиця просп проспект пров провулок пл площа бульв бульвар м місто смт с село буд будинок в у біля поруч ' +
    'ул улица город г возле рядом street st avenue ave city in near').split(' ').forEach(function (w) { STOP[w] = 1; });

  function norm(t) { return (t || '').toLowerCase().replace(/[’ʼ`´]/g, "'").replace(/ё/g, 'е'); }
  function tokens(t) { return norm(t).split(/[\s,.;:№#"«»()\/]+/).filter(Boolean); }

  // Написання з пробілом («кривий ріг») порівнюємо послідовностями слів, решта
  // написань у списку через пробіл, тож двослівні міста перелічено окремо.
  var TWO_WORDS = { 'Кривий Ріг': 1, 'Біла Церква': 1 };
  var FORMS = [];
  CITIES.forEach(function (c) {
    FORMS.push([tokens(c[0]), c], [tokens(c[1]), c]);
    var more = tokens(c[5]);
    if (TWO_WORDS[c[0]]) for (var i = 0; i < more.length; i += 2) FORMS.push([more.slice(i, i + 2), c]);
    else more.forEach(function (w) { FORMS.push([[w], c]); });
  });

  function km(lat1, lon1, lat2, lon2) {
    var r = Math.PI / 180, x = (lon2 - lon1) * r * Math.cos((lat1 + lat2) / 2 * r), y = (lat2 - lat1) * r;
    return Math.sqrt(x * x + y * y) * 6371;
  }

  /** Місто й решта слів запиту: «Львів, вул. Городоцька» → Львів + [городоцька]. */
  function parse(query) {
    var ws = tokens(query), city = null;
    for (var i = 0; i < ws.length && !city; i++) {
      for (var f = 0; f < FORMS.length; f++) {
        var form = FORMS[f][0];
        if (form.every(function (w, k) { return ws[i + k] === w; })) {
          city = FORMS[f][1];
          ws.splice(i, form.length);
          break;
        }
      }
    }
    return { city: city, words: ws.filter(function (w) { return !STOP[w]; }) };
  }

  /**
   * data: вміст /data/ukryttia.json; wanted(it): фільтр виду точки.
   * inCity: скільки таких точок у місті взагалі, щоб відрізнити «немає такої
   * вулиці» від «немає даних про місто».
   */
  function find(data, query, wanted) {
    var q = parse(query), c = q.city;
    var pool = data.items.filter(function (it) {
      return wanted(it) && (!c || km(c[2], c[3], it[0], it[1]) <= c[4]);
    });
    function hay(it) { return it[3] + ' ' + it[4] + ' ' + data.sources[it[7]] + ' ' + data.kinds[it[2]]; }
    var items = pool;
    if (q.words.length) {
      // Спершу цілі слова: «Стрий» це місто, а не «вул. Стрийська». Частину
      // слова («Городоц») шукаємо, лише коли цілих збігів немає.
      items = pool.filter(function (it) {
        var have = tokens(hay(it));
        return q.words.every(function (w) { return have.indexOf(w) >= 0; });
      });
      if (!items.length) items = pool.filter(function (it) {
        var h = norm(hay(it));
        return q.words.every(function (w) { return h.indexOf(w) >= 0; });
      });
    }
    return {
      city: c && { uk: c[0], en: c[1], lat: c[2], lon: c[3], official: OFFICIAL[c[0]] || '' },
      words: q.words, items: items, inCity: c ? pool.length : 0
    };
  }

  root.shelterSearch = { find: find, parse: parse, km: km, cities: CITIES, dsns: DSNS, official: OFFICIAL };
})(typeof window === 'undefined' ? globalThis : window);
