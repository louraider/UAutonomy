import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:uautonomy/downloads/download_manager.dart';

import 'fake_packs.dart';

Future<void> tick() => Future<void>.delayed(Duration.zero);

void main() {
  final catalog = [
    pack('map-kyivska', 'map', region: 'kyivska', title: 'Карта: Київська'),
    pack('map-kyiv', 'map', region: 'kyiv', title: 'Карта: Київ'),
    pack('map-lvivska', 'map', region: 'lvivska', title: 'Карта: Львівська'),
    pack(recommendedEncyclopediaId, 'content', size: 400),
    pack('zim-wikipedia-uk-top', 'content', size: 3000),
    pack('model-e2b', 'model', modelId: 'gemma-e2b', size: 3000),
    pack('model-12b', 'model', modelId: 'mamay-12b', size: 7000),
  ];

  test('каталог відкривається сам і дає рекомендований набір', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    expect(m.catalogStatus, CatalogStatus.ready);
    expect(m.recommendedModelId, 'gemma-e2b');
    expect(m.recommendedSet(regionId: 'lvivska').map((p) => p.id), [
      'map-lvivska',
      recommendedEncyclopediaId,
      'model-e2b',
    ]);
    // Для Київської області додаємо й Київ.
    expect(
      m.recommendedSet(regionId: 'kyivska').map((p) => p.id),
      containsAllInOrder(['map-kyivska', 'map-kyiv']),
    );
    expect(m.mapRegions.map((r) => r.$2), ['Київ', 'Київська', 'Львівська']);
  });

  test('без інтернету показуємо зрозумілу помилку, не сирий текст', () async {
    final b = FakeBackend(catalog)
      ..catalogError =
          'AnyhowException(помилка мережі: io: failed to lookup address information)';
    final m = DownloadManager(b);
    await m.ensureCatalog();
    expect(m.catalogStatus, CatalogStatus.failed);
    expect(m.catalogError, contains('Немає зв’язку'));
    b.catalogError = null;
    await m.ensureCatalog();
    expect(m.catalogStatus, CatalogStatus.ready);
  });

  test('нова версія карти видно без перезапуску', () async {
    final b = FakeBackend(catalog)
      ..installedList.add(pack('map-kyiv', 'map', region: 'kyiv'));
    final m = DownloadManager(b);
    await m.refreshCatalog(maxAge: Duration.zero);
    expect(m.catalogStatus, CatalogStatus.none, reason: 'сам не відкриває');
    await m.ensureCatalog();
    expect(m.stateOf('map-kyiv'), PackState.installed);

    b.catalog = [pack('map-kyiv', 'map', region: 'kyiv', version: '2')];
    await m.refreshCatalog();
    expect(m.stateOf('map-kyiv'), PackState.installed, reason: 'ще свіжий');
    await m.refreshCatalog(maxAge: Duration.zero);
    expect(m.stateOf('map-kyiv'), PackState.update);

    // Без зв'язку лишається те, що було, і без помилки на екрані.
    b.catalogError = 'немає мережі';
    await m.refreshCatalog(maxAge: Duration.zero);
    expect(m.catalogStatus, CatalogStatus.ready);
    expect(m.stateOf('map-kyiv'), PackState.update);
  });

  test('тихе оновлення не підміняє щойно відкритий інший каталог', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    b.catalogGate = Completer<void>();
    final quiet = m.refreshCatalog(maxAge: Duration.zero);
    final other = m.loadCatalog('http://192.168.1.5:8642');
    b.catalogGate!.complete();
    await Future.wait([quiet, other]);
    expect(m.catalogUrl, 'http://192.168.1.5:8642');
    expect(m.catalogStatus, CatalogStatus.ready);
    expect(b.fetched.last, 'http://192.168.1.5:8642');
  });

  test('черга качає по одному і пропускає встановлене', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    var installedCalls = 0;
    m.onInstalled = () => installedCalls++;
    await m.ensureCatalog();
    m.enqueue(['map-lvivska', recommendedEncyclopediaId, 'map-lvivska']);
    await tick();
    expect(m.queue, ['map-lvivska', recommendedEncyclopediaId]);
    expect(b.started, ['map-lvivska']);
    expect(m.stateOf('map-lvivska'), PackState.downloading);
    expect(m.stateOf(recommendedEncyclopediaId), PackState.queued);

    b.progress('map-lvivska', 500, 1000);
    await tick();
    expect(m.progress?.done, BigInt.from(500));

    await b.finish('map-lvivska');
    await tick();
    expect(m.stateOf('map-lvivska'), PackState.installed);
    expect(b.started, ['map-lvivska', recommendedEncyclopediaId]);
    await b.finish(recommendedEncyclopediaId);
    await tick();
    await tick();
    expect(m.queue, isEmpty);
    expect(m.busy, isFalse);
    expect(installedCalls, 2);

    m.enqueue(['map-lvivska']);
    await tick();
    expect(b.started.length, 2, reason: 'встановлене вдруге не качаємо');
  });

  test('пауза і продовження з того ж пакета', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.enqueue(['model-e2b', 'map-kyiv']);
    await tick();
    b.progress('model-e2b', 100, 3000);
    await tick();
    m.pause();
    await tick();
    await tick();
    expect(m.paused, isTrue);
    expect(m.error, isNull, reason: 'пауза не є помилкою');
    expect(m.stateOf('model-e2b'), PackState.paused);
    expect(m.queue, ['model-e2b', 'map-kyiv']);

    m.resume();
    await tick();
    expect(b.started, ['model-e2b', 'model-e2b']);
    await b.finish('model-e2b');
    await tick();
    expect(b.started.last, 'map-kyiv');
  });

  test('обрив мережі зупиняє чергу, «Продовжити» качає далі', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.enqueue(['map-kyiv', 'map-lvivska']);
    await tick();
    await b.fail(
      'map-kyiv',
      'AnyhowException(помилка мережі: connection reset)',
    );
    await tick();
    await tick();
    expect(m.stateOf('map-kyiv'), PackState.failed);
    expect(m.error, contains('Немає зв’язку'));
    expect(b.started, ['map-kyiv'], reason: 'без мережі далі не йдемо');

    m.resume();
    await tick();
    expect(m.error, isNull);
    expect(b.started, ['map-kyiv', 'map-kyiv']);
  });

  test('прибрати поточний пакет з черги — черга йде далі', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.enqueue(['model-12b', 'map-kyiv']);
    await tick();
    m.remove('model-12b');
    await tick();
    await tick();
    expect(m.paused, isFalse);
    expect(m.queue, ['map-kyiv']);
    expect(b.started, ['model-12b', 'map-kyiv']);
    expect(m.stateOf('model-12b'), PackState.available);
  });

  test('налаштування: область і перший запуск', () async {
    final dir = await Directory.systemTemp.createTemp('uaut-prefs');
    final p = DownloadPrefs(dir.path);
    expect(p.region, isNull);
    expect(p.welcomeDone, isFalse);
    p.region = 'lvivska';
    p.markWelcomeDone();
    final q = DownloadPrefs(dir.path);
    expect(q.region, 'lvivska');
    expect(q.welcomeDone, isTrue);
    await dir.delete(recursive: true);
  });

  test('старий welcome_done без показу екрана не ховає «Вітаємо»', () async {
    final dir = await Directory.systemTemp.createTemp('uaut-prefs-old');
    File('${dir.path}/downloads.json')
        .writeAsStringSync('{"welcome_done": true}');
    expect(DownloadPrefs(dir.path).welcomeDone, isFalse);
    await dir.delete(recursive: true);
  });

  test('«Додати до черги» не вмикає призупинену чергу', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.enqueue(['map-kyiv']);
    await tick();
    m.pause();
    await tick();
    await tick();
    expect(m.queuePaused, isTrue);
    m.addToQueue(['map-lvivska']);
    await tick();
    expect(m.paused, isTrue);
    expect(m.queue, ['map-kyiv', 'map-lvivska']);
    expect(b.started, ['map-kyiv'], reason: 'нічого нового не почалося');
    // На порожній черзі «додати» одразу качає.
    final m2 = DownloadManager(FakeBackend(catalog));
    await m2.ensureCatalog();
    m2.addToQueue(['map-kyiv']);
    await tick();
    expect(m2.stateOf('map-kyiv'), PackState.downloading);
  });

  test('уже збережене не рахуємо в залишок черги', () async {
    final b = FakeBackend(catalog)..saved['model-e2b'] = 1000;
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.addToQueue(['model-e2b', 'map-kyiv']);
    m.pause();
    expect(m.savedBytes('model-e2b'), 1000);
    expect(m.queueSavedBytes, 1000);
    // 3000 − 1000 + 1000 (карта)
    expect(m.queuedBytes, 3000);
    b.saved['map-kyiv'] = 999999;
    expect(m.savedBytes('map-kyiv'), 1000, reason: 'не більше за розмір');
  });

  test('черга переживає перезапуск і чекає на «Продовжити»', () async {
    final dir = await Directory.systemTemp.createTemp('uaut-queue');
    addTearDown(() => dir.delete(recursive: true));
    final b = FakeBackend(catalog);
    final m = DownloadManager(b)..attachPrefs(DownloadPrefs(dir.path));
    await m.ensureCatalog();
    m.enqueue(['model-e2b', 'map-kyiv', 'map-lvivska']);
    await tick();
    await b.finish('model-e2b');
    await tick();
    expect(DownloadPrefs(dir.path).queue, ['map-kyiv', 'map-lvivska']);

    // Новий запуск: каталог ще не відкрито, карту Львівщини тим часом
    // поставили з флешки.
    final b2 = FakeBackend(catalog);
    b2.installedList.add(catalog.firstWhere((p) => p.id == 'map-lvivska'));
    final m2 = DownloadManager(b2)..attachPrefs(DownloadPrefs(dir.path));
    expect(m2.queue, ['map-kyiv', 'map-lvivska']);
    expect(m2.paused, isTrue);
    expect(m2.restored, isTrue);
    expect(b2.started, isEmpty, reason: 'без дозволу не качаємо');
    await m2.resume();
    await tick();
    expect(m2.catalogStatus, CatalogStatus.ready);
    expect(b2.started, ['map-kyiv']);
    await b2.finish('map-kyiv');
    await tick();
    expect(m2.queue, isEmpty, reason: 'встановлене з флешки пропущено');
    expect(DownloadPrefs(dir.path).queue, isEmpty);
  });

  test('«Продовжити», поки каталог ще відкривається, чекає на нього', () async {
    final dir = await Directory.systemTemp.createTemp('uaut-q-loading');
    addTearDown(() => dir.delete(recursive: true));
    DownloadPrefs(dir.path).saveQueue(['map-kyiv'], paused: true);
    final b = FakeBackend(catalog)..catalogGate = Completer<void>();
    final m = DownloadManager(b)..attachPrefs(DownloadPrefs(dir.path));
    final loading = m.ensureCatalog();
    final resumed = m.resume();
    b.catalogGate!.complete();
    await loading;
    await resumed;
    await tick();
    expect(b.started, ['map-kyiv']);
  });

  test('пакета немає в цьому каталозі: не зникає мовчки', () async {
    final b = FakeBackend(catalog);
    final m = DownloadManager(b);
    await m.ensureCatalog();
    m.addToQueue(['map-kyiv']);
    m.pause();
    await tick();
    await tick();
    b.catalog = [catalog.first];
    await m.loadCatalog('http://192.168.1.5:8642');
    await m.resume();
    await tick();
    expect(m.queue, ['map-kyiv']);
    expect(m.paused, isTrue);
    expect(m.error, contains('немає в цьому каталозі'));
    // Прибрати з черги можна й призупинений пакет.
    m.remove('map-kyiv');
    expect(m.queue, isEmpty);
    expect(m.current, isNull);
    expect(m.stateOf('map-kyiv'), isNot(PackState.paused));
  });
}
