// Набір для закладів: підставляє введене у табличку, пам'ятку й аркуш інструктажу
// і друкує один документ у його справжньому розмірі. Нічого нікуди не надсилає.
(function () {
  var form = document.getElementById('kit');
  if (!form) return;
  var sign = document.getElementById('doc-sign');
  // Найменша табличка має бути не менша за 30 × 20 см, а A4 вузький на 3 мм, тому A3.
  var SIZES = { s: [420, 297], m: [600, 400], l: [1000, 600] };
  var SIGN = {
    shelter: "Об'єкт забезпечений укриттям",
    space: "Об'єкт забезпечений безпечним простором",
    none: "Об'єкт не забезпечений укриттям"
  };

  function val(name) {
    var el = form.elements[name];
    return el ? String(el.value).trim() : '';
  }

  function update() {
    // Порожнє поле лишається лінією, щоб дописати від руки.
    document.querySelectorAll('[data-f]').forEach(function (el) {
      var text = el.dataset.f.split('+').map(val).filter(Boolean).join(', ');
      el.textContent = text;
      el.classList.toggle('line', !text);
    });
    var size = SIZES[val('size')], away = form.elements.away.checked && val('kind') === 'shelter';
    sign.style.setProperty('--w', size[0] + 'mm');
    sign.style.setProperty('--h', size[1] + 'mm');
    sign.style.setProperty('--ratio', size[0] + ' / ' + size[1]);
    document.getElementById('sign-text').textContent = SIGN[val('kind')];
    document.getElementById('sign-more').hidden = !away;
    document.getElementById('away-row').hidden = val('kind') !== 'shelter';
    document.querySelectorAll('[data-warn]').forEach(function (el) {
      var w = el.dataset.warn;
      el.hidden = !(w === val('size') + '-' + val('kind') || w === val('size'));
    });
  }

  function print(id) {
    var isSign = id === 'doc-sign', size = SIZES[val('size')];
    var css = document.getElementById('page-size') || document.head.appendChild(document.createElement('style'));
    css.id = 'page-size';
    css.textContent = isSign
      ? '@page { size: ' + size[0] + 'mm ' + size[1] + 'mm; margin: 0; }'
      : '@page { size: A4; margin: 12mm; }';
    document.querySelectorAll('.kit-doc').forEach(function (d) { d.classList.toggle('to-print', d.id === id); });
    if (window.gtag) window.gtag('event', 'kit_print', { document: id });
    window.print();
  }

  form.addEventListener('input', update);
  form.addEventListener('submit', function (e) { e.preventDefault(); });
  document.querySelectorAll('[data-print]').forEach(function (b) {
    b.addEventListener('click', function () { print(b.dataset.print); });
  });
  update();
})();
