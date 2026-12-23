// Картки в кишеню: збирає картки родини у браузері й друкує їх.
// Дані нікуди не надсилаються й не зберігаються: сторінка не вантажить аналітику,
// а її CSP (connect-src 'none') забороняє браузеру будь-які запити з даними.
(function () {
  var form = document.getElementById('family');
  if (!form) return;
  var T = JSON.parse(document.getElementById('family-text').textContent);
  var people = document.getElementById('people'), extra = document.getElementById('extra');
  var filled = document.getElementById('cards-filled'), blank = document.getElementById('cards-blank');
  var n = 0;

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text) e.textContent = text;
    return e;
  }

  function addFrom(tplId, list) {
    var row = document.getElementById(tplId).content.firstElementChild.cloneNode(true);
    n += 1;
    row.querySelectorAll('input[type=radio]').forEach(function (r) { r.name = 'kind' + n; });
    row.querySelector('.fam-del').addEventListener('click', function () {
      row.remove(); update();
      list.parentElement.querySelector('.fam-add').focus();
    });
    list.appendChild(row);
    return row;
  }

  function get(row, key) {
    var i = row.querySelector('[data-k=' + key + ']');
    return i ? i.value.trim() : '';
  }

  function common(name) { return form.elements[name].value.trim(); }

  // Порожнє поле стає лінією, щоб дописати ручкою.
  function value(text, cls) { return el('p', cls + (text ? '' : ' pc-line'), text); }

  function back(card, p) {
    var b = el('div', 'pc-side');
    if (p.places) {
      b.append(el('p', 'pc-label', T.near), value(p.near, 'pc-value'), el('p', 'pc-label', T.far), value(p.far, 'pc-value'));
      if (p.kind === 'adult' && p.pickup) b.append(el('p', 'pc-label', T.pickup), value(p.pickup, 'pc-value'));
    }
    if (p.kind !== 'adult') b.append(el('p', 'pc-sos', T.sos));
    card.append(b);
  }

  function front(card, p) {
    var f = el('div', 'pc-side');
    f.append(value(p.name, 'pc-name'));
    if (!p.name) f.append(el('p', 'pc-label', T.nameHint));
    if (p.born) f.append(el('p', 'pc-label', T.born + ' ' + p.born));
    f.append(el('p', 'pc-ask', T.ask[p.kind]));
    p.contacts.forEach(function (c) {
      var r = el('p', 'pc-contact');
      if (c.label || c.phone) r.append(el('span', '', c.label), el('b', '', c.phone));
      if (!c.phone) r.classList.add('pc-line');
      f.append(r);
    });
    card.append(f);
  }

  function makeCard(p) {
    var card = el('article', 'pc pc-' + p.kind);
    back(card, p); front(card, p);
    return card;
  }

  function empty(min) {
    var a = [];
    while (a.length < min) a.push({ label: '', phone: '' });
    return a;
  }

  function update() {
    var rows = Array.prototype.map.call(people.children, function (row) {
      return {
        kind: row.querySelector('input[type=radio]:checked').value,
        name: get(row, 'name'), born: get(row, 'born'),
        label: get(row, 'label') || get(row, 'name'), phone: get(row, 'phone'),
        places: row.querySelector('[data-k=places]').checked
      };
    });
    var others = Array.prototype.map.call(extra.children, function (row) {
      return { label: get(row, 'label'), phone: get(row, 'phone') };
    }).filter(function (c) { return c.label || c.phone; });
    filled.replaceChildren.apply(filled, rows.map(function (p, i) {
      // На картці всі, в кого є номер, крім самого власника.
      p.contacts = rows.filter(function (o, j) { return j !== i && o.phone; }).concat(others);
      if (!p.contacts.length) p.contacts = empty(3);
      p.near = common('near'); p.far = common('far'); p.pickup = common('pickup');
      return makeCard(p);
    }));
  }

  function print(id) {
    document.querySelectorAll('.kit-doc').forEach(function (d) { d.classList.toggle('to-print', d.id === id); });
    window.print();
  }

  for (var i = 0; i < 4; i += 1) {
    blank.append(makeCard({ kind: 'blank', name: '', born: '', places: true, near: '', far: '', contacts: empty(3) }));
  }
  ['child', 'adult', 'older'].forEach(function (kind) {
    addFrom('tpl-person', people).querySelector('input[value=' + kind + ']').checked = true;
  });
  addFrom('tpl-extra', extra);

  document.getElementById('add-person').addEventListener('click', function () {
    var row = addFrom('tpl-person', people);
    row.querySelector('input[value=adult]').checked = true;
    update(); row.querySelector('[data-k=name]').focus();
  });
  document.getElementById('add-extra').addEventListener('click', function () {
    addFrom('tpl-extra', extra).querySelector('[data-k=label]').focus();
  });
  form.addEventListener('input', update);
  form.addEventListener('submit', function (e) { e.preventDefault(); });
  document.querySelectorAll('[data-print]').forEach(function (b) {
    b.addEventListener('click', function () { print(b.dataset.print); });
  });
  update();
})();
