// node --test tools/site/tests/*.test.mjs
// Пошук укриттів за адресою на справжніх даних сайту.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import "../../../site/ukryttia-poshuk.js";

const data = JSON.parse(readFileSync(new URL("../../../site/data/ukryttia.json", import.meta.url)));
const { find, parse, km } = globalThis.shelterSearch;
const all = (q) => find(data, q, () => true);

test("місто впізнаємо різними мовами й у відмінках", () => {
  for (const [q, city, words] of [
    ["Харків", "Харків", []],
    ["укриття в Харькове", "Харків", ["укриття"]],
    ["м. Одеса", "Одеса", []],
    ["Кривий Ріг, вул. Соборності", "Кривий Ріг", ["соборності"]],
    ["кривой рог", "Кривий Ріг", []],
    ["Bila Tserkva", "Біла Церква", []],
    ["Львов", "Львів", []],
    ["Кам’янське", "Кам'янське", []],
    ["Городоцька 36 Львів", "Львів", ["городоцька", "36"]],
  ]) {
    const r = parse(q);
    assert.equal(r.city?.[0], city, q);
    assert.deepEqual(r.words, words, q);
  }
  // Вулиця з назвою міста це не місто.
  assert.equal(parse("вул. Харківська").city, null);
});

test("знайдене за містом лежить у цьому місті", () => {
  for (const q of ["Київ", "Львів", "Одеса", "Дніпро", "Житомир", "Полтава", "Рівне", "Тернопіль", "Чернівці"]) {
    const r = all(q);
    assert.ok(r.items.length > 5, `${q}: ${r.items.length}`);
    for (const it of r.items) assert.ok(km(r.city.lat, r.city.lon, it[0], it[1]) <= 18, q);
  }
});

test("місто без даних не видає вулиць інших міст", () => {
  for (const q of ["Харків", "Чернігів", "Суми", "Запоріжжя", "Харків, Шевченка"]) {
    const r = all(q);
    assert.equal(r.items.length, 0, q);
    assert.equal(r.inCity, 0, q);
  }
});

test("вулиця, якої в місті немає, відрізняється від міста без даних", () => {
  const r = all("Львів, Хрещатик");
  assert.equal(r.items.length, 0);
  assert.ok(r.inCity > 1000);
});

test("ціле слово важливіше за частину, частина теж працює", () => {
  assert.ok(all("Стрий").items.every((it) => !/Стрийськ/.test(it[4]) || /Стрий([^а-яіїєґ]|$)/.test(it[4])));
  assert.ok(all("Львів, Городоц").items.length > 0);
  assert.ok(all("Львів, Городоцька").items.every((it) => /Городоцьк/i.test(it[3] + it[4])));
});
