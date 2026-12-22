import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/src/rust/api/device.dart' as device;
import 'package:uautonomy/src/rust/api/packs.dart' as packs;
import 'package:uautonomy/src/rust/api/packs.dart' show PackView, ProgressView;
import 'package:uautonomy/stats/stats.dart';

/// Офіційний каталог: пакети лежать у GitHub Releases проєкту (тег `packs`).
const officialCatalogUrl =
    'https://github.com/louraider/UAutonomy/releases/download/packs/catalog.json';

/// Невелика медична енциклопедія, яку радимо всім.
const recommendedEncyclopediaId = 'zim-wikipedia-uk-medicine';

/// Те саме для англійського інтерфейсу (якщо пакет є в каталозі).
const recommendedEncyclopediaIdEn = 'zim-wikipedia-en-medicine';

/// Пакет коротких відео до карток першої допомоги (кілька десятків МБ).
const videoPackId = 'video-first-aid';

/// Те, що менеджеру потрібно від ядра. Окремий інтерфейс, щоб чергу можна
/// було перевірити тестом без Rust і без мережі.
abstract class PackBackend {
  Future<List<PackView>> fetchCatalog(String url);
  Stream<ProgressView> download(String id);
  void cancel();
  List<PackView> installed();

  /// Модель, яку радимо для цього пристрою, з урахуванням каталогу.
  Future<String?> recommendedModelId();

  /// Чи вмикати модель за замовчуванням. На слабкому телефоні модель
  /// запуститься, але повільно, тож у наборі вона лишається невибраною.
  Future<bool> modelByDefault();
  Future<int> freeDiskBytes();

  /// Скільки байтів пакета вже лежить у теці завантаження (готові файли
  /// і `.part`). Для докачки місце потрібне лише під решту.
  int savedBytes(String id);
}

class RustPackBackend implements PackBackend {
  RustPackBackend({this.dataDir});

  /// Тека даних застосунку: ядро тримає незавершені завантаження в
  /// `downloads/<id>`. Без неї вважаємо, що збереженого немає.
  final String? dataDir;

  /// Картки перебудовуються на кожен шматок завантаження, а читати теку
  /// щоразу ні до чого: значення живе дві секунди.
  final _savedCache = <String, (int, DateTime)>{};

  @override
  int savedBytes(String id) {
    final hit = _savedCache[id];
    final now = DateTime.now();
    if (hit != null && now.difference(hit.$2) < const Duration(seconds: 2)) {
      return hit.$1;
    }
    final n = _scanSaved(id);
    _savedCache[id] = (n, now);
    return n;
  }

  int _scanSaved(String id) {
    final root = dataDir;
    if (root == null ||
        id.contains('/') ||
        id.contains(r'\') ||
        id.contains('..')) {
      return 0;
    }
    final d = Directory('$root/downloads/$id');
    var sum = 0;
    try {
      if (!d.existsSync()) return 0;
      for (final f in d.listSync(recursive: true, followLinks: false)) {
        if (f is File) sum += f.lengthSync();
      }
    } catch (_) {}
    return sum;
  }

  @override
  Future<List<PackView>> fetchCatalog(String url) =>
      packs.fetchCatalog(url: url);

  @override
  Stream<ProgressView> download(String id) => packs.downloadPack(id: id);

  @override
  void cancel() => packs.cancelDownload();

  @override
  List<PackView> installed() => packs.installedPacks();

  @override
  Future<String?> recommendedModelId() async =>
      (await device.recommendation()).modelId;

  @override
  Future<bool> modelByDefault() async =>
      (await device.recommendation()).aiByDefault;

  @override
  Future<int> freeDiskBytes() async =>
      (await device.hardwareInfo()).freeDiskMb.toInt() * 1024 * 1024;
}

enum CatalogStatus { none, loading, ready, failed }

/// Стан окремого пакета для кнопки.
enum PackState {
  available,
  update,
  queued,
  downloading,
  paused,
  failed,
  installed,
}

/// Черга завантажень для всього застосунку. Пакети качаються по одному
/// (ядро вміє одне завантаження за раз), перерване продовжується з місця
/// зупинки. Каталог відкривається сам, без введення адреси.
class DownloadManager extends ChangeNotifier {
  DownloadManager(this._backend, {this.onInstalled});

  final PackBackend _backend;

  /// Викликається після кожного встановленого пакета (оновити бібліотеку).
  VoidCallback? onInstalled;

  static DownloadManager? _instance;

  /// Спільний менеджер застосунку (з Rust-ядром). `main` ставить свій,
  /// з текою даних, щоб рахувати вже збережене.
  static DownloadManager get instance =>
      _instance ??= DownloadManager(RustPackBackend());

  static set instance(DownloadManager m) => _instance = m;

  DownloadPrefs? _prefs;
  String? _savedQueue;

  /// Черга переживає закриття застосунку: ідентифікатори, порядок і
  /// пауза лежать у `downloads.json`. Після перезапуску черга стоїть на
  /// паузі: людина сама вирішує, чи качати зараз (мобільний інтернет,
  /// заряд), і бачить «Продовжити з місця зупинки».
  void attachPrefs(DownloadPrefs prefs) {
    _prefs = prefs;
    if (_queue.isNotEmpty) return;
    final saved = prefs.queue;
    if (saved.isEmpty) return;
    _queue.addAll(saved);
    paused = true;
    restored = true;
    _savedQueue = _queueState();
    notifyListeners();
  }

  /// Черга прийшла з минулого запуску і ще не продовжена.
  bool restored = false;

  String _queueState() => jsonEncode([_queue, paused]);

  @override
  void notifyListeners() {
    final p = _prefs;
    if (p != null) {
      final now = _queueState();
      if (now != _savedQueue) {
        _savedQueue = now;
        p.saveQueue(_queue, paused: paused);
      }
    }
    super.notifyListeners();
  }

  CatalogStatus catalogStatus = CatalogStatus.none;
  String catalogUrl = officialCatalogUrl;
  String? catalogError;
  List<PackView> catalog = const [];
  String? recommendedModelId;

  /// false: модель у рекомендованому наборі є, але не позначена.
  bool modelByDefault = true;
  int? freeDisk;

  final List<String> _queue = [];
  String? current;
  ProgressView? progress;
  bool paused = false;
  String? error;
  String? failedId;
  bool _pauseRequested = false;
  bool _running = false;
  Set<String> _installedIds = {};
  Map<String, String> _installedVersions = {};

  /// Черга, включно з поточним пакетом.
  List<String> get queue => List.unmodifiable(_queue);

  bool get busy => _running;
  bool get hasWork => _queue.isNotEmpty;
  bool get isOfficial => catalogUrl == officialCatalogUrl;

  PackView? pack(String id) {
    for (final p in catalog) {
      if (p.id == id) return p;
    }
    return null;
  }

  /// Пакет карти для області з каталогу.
  PackView? mapFor(String regionId) {
    for (final p in catalog) {
      if (p.kind == 'map' && p.region == regionId) return p;
    }
    return null;
  }

  /// Пакет моделі з каталогу за ідентифікатором моделі.
  PackView? modelPack(String? modelId) {
    if (modelId == null) return null;
    for (final p in catalog) {
      if (p.kind == 'model' && p.modelId == modelId) return p;
    }
    return null;
  }

  void refreshInstalled() {
    final list = _backend.installed();
    _installedIds = {for (final p in list) p.id};
    _installedVersions = {for (final p in list) p.id: p.version};
    notifyListeners();
  }

  bool isInstalled(String id) {
    final p = pack(id);
    final v = _installedVersions[id];
    if (p == null) return v != null;
    return p.installed || v == p.version;
  }

  PackState stateOf(String id) {
    if (isInstalled(id)) return PackState.installed;
    if (failedId == id) return PackState.failed;
    if (current == id) return paused ? PackState.paused : PackState.downloading;
    if (_queue.contains(id)) {
      return paused ? PackState.paused : PackState.queued;
    }
    if (_installedIds.contains(id)) return PackState.update;
    return PackState.available;
  }

  /// Відкриває каталог, якщо його ще немає або минула спроба не вдалася.
  Future<void> ensureCatalog() async {
    if (catalogStatus == CatalogStatus.ready) return;
    // Уже відкривається: чекаємо на ту саму спробу, а не повертаємось одразу.
    final pending = _catalogLoad;
    if (catalogStatus == CatalogStatus.loading && pending != null) {
      return pending;
    }
    await loadCatalog();
  }

  /// Коли востаннє успішно відкрили каталог.
  DateTime? _catalogAt;
  bool _refreshing = false;

  /// Тихо перечитує вже відкритий каталог, якщо йому більше ніж [maxAge]:
  /// нову версію карти видно без перезапуску застосунку. Без зв'язку
  /// лишається той, що є. Поки щось качається, не чіпаємо.
  Future<void> refreshCatalog({
    Duration maxAge = const Duration(minutes: 10),
  }) async {
    final at = _catalogAt;
    if (catalogStatus != CatalogStatus.ready ||
        _refreshing ||
        _running ||
        (at != null && DateTime.now().difference(at) < maxAge)) {
      return;
    }
    _refreshing = true;
    final url = catalogUrl;
    try {
      final fresh = await _backend.fetchCatalog(url);
      if (url != catalogUrl) {
        // Тим часом відкрили інший каталог, а ядро качає з останнього
        // отриманого: повертаємо йому потрібний.
        await loadCatalog();
        return;
      }
      catalog = fresh;
      _catalogAt = DateTime.now();
      refreshInstalled();
    } catch (_) {
      // Немає зв'язку: спробуємо наступного разу.
    } finally {
      _refreshing = false;
    }
  }

  Future<void>? _catalogLoad;

  Future<void> loadCatalog([String? url]) {
    final f = _loadCatalog(url);
    _catalogLoad = f;
    return f;
  }

  Future<void> _loadCatalog([String? url]) async {
    final u = (url ?? catalogUrl).trim();
    if (u.isEmpty) return;
    catalogUrl = u;
    catalogStatus = CatalogStatus.loading;
    catalogError = null;
    // Каталог часто просять з initState панелі, тобто посеред побудови
    // екрана; сповіщення в ту ж мить давало «setState() called during
    // build». Сповіщаємо одразу після кадру.
    await Future<void>.value();
    notifyListeners();
    try {
      catalog = await _backend.fetchCatalog(u);
      catalogStatus = CatalogStatus.ready;
      _catalogAt = DateTime.now();
    } catch (e) {
      catalogStatus = CatalogStatus.failed;
      catalogError = errorText(e);
    }
    _installedIds = {for (final p in _backend.installed()) p.id};
    _installedVersions = {
      for (final p in _backend.installed()) p.id: p.version,
    };
    notifyListeners();
    // Рекомендація залежить від моделей у каталозі й вільного місця.
    try {
      recommendedModelId = await _backend.recommendedModelId();
      modelByDefault = await _backend.modelByDefault();
      freeDisk = await _backend.freeDiskBytes();
    } catch (_) {}
    notifyListeners();
  }

  /// Ставить пакети в чергу (вже встановлені й ті, що в черзі, пропускає)
  /// і запускає завантаження, навіть якщо черга стояла на паузі.
  void enqueue(Iterable<String> ids) {
    _add(ids);
    if (failedId != null && _queue.contains(failedId)) {
      failedId = null;
      error = null;
    }
    resume();
  }

  /// Додає пакети в кінець черги і нічого не вмикає: призупинена черга
  /// лишається на паузі, поки людина не натисне «Продовжити».
  void addToQueue(Iterable<String> ids) {
    final wasEmpty = _queue.isEmpty;
    _add(ids);
    notifyListeners();
    if (wasEmpty && !paused) _pump();
  }

  void _add(Iterable<String> ids) {
    for (final id in ids) {
      if (isInstalled(id) || _queue.contains(id)) continue;
      _queue.add(id);
    }
  }

  /// Чи стоїть черга на паузі з пакетами в ній: тоді нове додаємо до черги,
  /// а не вмикаємо завантаження.
  bool get queuePaused => paused && _queue.isNotEmpty;

  /// Скільки байтів пакета вже на диску (докачка продовжиться звідти).
  int savedBytes(String id) {
    final size = pack(id)?.sizeBytes.toInt();
    final p = progress;
    var n = 0;
    if (current == id && p != null && p.done > BigInt.zero) {
      // Під час завантаження ядро саме каже, скільки вже є.
      n = p.done.toInt();
    } else {
      try {
        n = _backend.savedBytes(id);
      } catch (_) {}
    }
    if (size != null && n > size) n = size;
    return n < 0 ? 0 : n;
  }

  /// Зупиняє поточне завантаження; продовжиться з місця зупинки.
  void pause() {
    if (!_running) {
      paused = _queue.isNotEmpty;
      notifyListeners();
      return;
    }
    _pauseRequested = true;
    _backend.cancel();
  }

  /// Продовжує чергу. Після перезапуску каталогу ще немає, а ядро качає
  /// лише з відкритого каталогу, тож спершу відкриваємо його.
  Future<void> resume() async {
    paused = false;
    restored = false;
    error = null;
    failedId = null;
    notifyListeners();
    if (catalogStatus != CatalogStatus.ready) {
      await ensureCatalog();
      if (catalogStatus != CatalogStatus.ready) {
        paused = _queue.isNotEmpty;
        error = catalogError;
        notifyListeners();
        return;
      }
    }
    _pump();
  }

  /// Прибирає пакет з черги (поточний зупиняється, частина файлу лишається
  /// для докачування пізніше).
  void remove(String id) {
    if (current == id && _running) {
      _queue.remove(id);
      _pauseRequested = true;
      _backend.cancel();
      // Решта черги піде далі, щойно поточне завантаження зупиниться.
      _resumeAfterStop = true;
    } else {
      _queue.remove(id);
      if (current == id) {
        current = null;
        progress = null;
      }
      if (failedId == id) {
        failedId = null;
        error = null;
      }
    }
    notifyListeners();
  }

  bool _resumeAfterStop = false;

  Future<void> _pump() async {
    if (_running || paused) return;
    _running = true;
    try {
      while (_queue.isNotEmpty && !paused) {
        final id = _queue.first;
        // Пакет з минулого запуску міг установитися з файлу чи з іншого
        // пристрою.
        if (isInstalled(id)) {
          _queue.removeAt(0);
          continue;
        }
        // Відкрито інший каталог (з іншого пристрою), і цього пакета там
        // немає: не викидаємо мовчки, а зупиняємось і кажемо чому.
        if (pack(id) == null) {
          failedId = id;
          error = tr(
            'Пакета «$id» немає в цьому каталозі. Поверніться до '
                'офіційного каталогу в «Пакетах» або приберіть його з черги.',
            'Pack “$id” is not in this catalogue. Go back to the official '
                'catalogue in “Downloads” or remove it from the queue.',
          );
          paused = true;
          break;
        }
        current = id;
        progress = null;
        notifyListeners();
        try {
          await for (final p in _backend.download(id)) {
            progress = p;
            notifyListeners();
          }
          _queue.remove(id);
          _installedIds.add(id);
          final v = pack(id)?.version;
          if (v != null) _installedVersions[id] = v;
          catalog = [
            for (final p in catalog) p.id == id ? _withInstalled(p) : p,
          ];
          onInstalled?.call();
          track('pack_install', {'pack': id, 'ok': 'yes'});
        } catch (e) {
          if (_pauseRequested) {
            _pauseRequested = false;
            if (_resumeAfterStop) {
              _resumeAfterStop = false;
            } else {
              paused = true;
            }
          } else {
            failedId = id;
            error = errorText(e);
            track('pack_install', {'pack': id, 'ok': 'no'});
            paused = true;
          }
        }
      }
    } finally {
      _running = false;
      current = paused && _queue.isNotEmpty ? _queue.first : null;
      progress = paused ? progress : null;
      _pauseRequested = false;
      _resumeAfterStop = false;
      notifyListeners();
      try {
        freeDisk = await _backend.freeDiskBytes();
        notifyListeners();
      } catch (_) {}
    }
  }

  /// Скільки байтів лишилося завантажити в черзі (без уже збереженого).
  int get queuedBytes {
    var sum = 0;
    for (final id in _queue) {
      sum += (pack(id)?.sizeBytes.toInt() ?? 0) - savedBytes(id);
    }
    return sum < 0 ? 0 : sum;
  }

  /// Скільки байтів черги вже на диску.
  int get queueSavedBytes {
    var sum = 0;
    for (final id in _queue) {
      sum += savedBytes(id);
    }
    return sum;
  }

  static PackView _withInstalled(PackView p) => PackView(
    id: p.id,
    title: p.title,
    description: p.description,
    tier: p.tier,
    kind: p.kind,
    version: p.version,
    sizeBytes: p.sizeBytes,
    installed: true,
    region: p.region,
    modelId: p.modelId,
  );

  /// Що радимо завантажити: карту своєї області (для Київської ще й
  /// Київ), медичну енциклопедію і модель ШІ, яка потягне на пристрої.
  List<PackView> recommendedSet({String? regionId}) {
    final out = <PackView>[];
    if (regionId != null) {
      final m = mapFor(regionId);
      if (m != null) out.add(m);
      if (regionId == 'kyivska') {
        final k = mapFor('kyiv');
        if (k != null) out.add(k);
      }
    }
    final enc =
        (isEn ? pack(recommendedEncyclopediaIdEn) : null) ??
        pack(recommendedEncyclopediaId);
    if (enc != null) out.add(enc);
    final video = pack(videoPackId);
    if (video != null) out.add(video);
    final model = modelPack(recommendedModelId);
    if (model != null) out.add(model);
    return out;
  }

  /// Області, для яких у каталозі є карта: (id, назва).
  List<(String, String)> get mapRegions {
    final out = <(String, String)>[];
    for (final p in catalog) {
      final r = p.region;
      if (p.kind != 'map' || r == null) continue;
      out.add((r, regionTitle(p)));
    }
    out.sort((a, b) => compareUk(a.$2, b.$2));
    return out;
  }

  /// Карти за назвою області в порядку української абетки.
  static int compareRegions(PackView a, PackView b) =>
      compareUk(regionTitle(a), regionTitle(b));

  static String regionTitle(PackView p) {
    const prefix = 'Карта: ';
    final uk = p.title.startsWith(prefix)
        ? p.title.substring(prefix.length)
        : p.title;
    final r = p.region;
    return r == null ? uk : regionName(r, uk);
  }
}

/// Невеликі налаштування завантажень: обрана область і чи показано
/// перший запуск. Звичайний JSON у теці даних.
class DownloadPrefs {
  DownloadPrefs(this.dir);

  final String dir;

  File get _file => File('$dir/downloads.json');

  Map<String, dynamic> _read() {
    try {
      final v = jsonDecode(_file.readAsStringSync());
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    return {};
  }

  void _write(Map<String, dynamic> m) {
    try {
      _file.writeAsStringSync(jsonEncode(m));
    } catch (_) {}
  }

  String? get region => _read()['region'] as String?;
  set region(String? v) => _write({..._read(), 'region': v});

  /// Які види важливих місць показувати на карті (null - типовий набір).
  Set<String>? get mapLayers =>
      (_read()['map_layers'] as List<dynamic>?)?.whereType<String>().toSet();
  set mapLayers(Set<String>? v) =>
      _write({..._read(), 'map_layers': v?.toList()});

  /// Людина вже бачила екран «Вітаємо». Ключ `welcome_seen`, а не старий
  /// `welcome_done`: той ставився й без показу, якщо пакети вже були, і такі
  /// люди (з картою, але без вибраної області) так і не бачили вибору.
  bool get welcomeDone => _read()['welcome_seen'] == true;
  void markWelcomeDone() => _write({..._read(), 'welcome_seen': true});

  /// Незавершена черга завантажень з минулого запуску.
  List<String> get queue {
    final v = _read()['queue'];
    if (v is! List) return const [];
    return [
      for (final x in v)
        if (x is String && x.isNotEmpty) x,
    ];
  }

  void saveQueue(List<String> ids, {required bool paused}) =>
      _write({..._read(), 'queue': ids, 'queue_paused': paused});
}

/// Назва пакета мовою інтерфейсу. Каталог пише назви українською; для карт
/// англійську назву беремо з області, решту (енциклопедії, моделі)
/// лишаємо як у каталозі.
String packTitle(PackView p) {
  final r = p.region;
  if (isEn && p.kind == 'model') return modelTitle(p.title);
  if (isEn && p.id == videoPackId) return 'Video: first aid';
  final en = isEn && p.kind != 'model' ? _zimEn[p.id] : null;
  if (en != null) return en.$1;
  if (!isEn || p.kind != 'map' || r == null) return p.title;
  return 'Map: ${DownloadManager.regionTitle(p)}';
}

/// Англійські назви й описи енциклопедій: каталог пише їх українською.
const _zimEn = <String, (String, String)>{
  'zim-wikipedia-uk-medicine': (
    'Wikipedia in Ukrainian: medicine',
    'Medical articles of the Ukrainian Wikipedia, offline.',
  ),
  'zim-wikipedia-uk-top': (
    'Wikipedia in Ukrainian: most popular articles',
    'The most read articles of the Ukrainian Wikipedia, offline.',
  ),
  'zim-wikipedia-uk-mini': (
    'Wikipedia in Ukrainian (short articles)',
    'The whole Ukrainian Wikipedia, the opening of each article, offline.',
  ),
  'zim-wikipedia-uk-nopic': (
    'Wikipedia in Ukrainian (full articles, no images)',
    'The whole Ukrainian Wikipedia without images, offline.',
  ),
  'zim-mdwiki-en': (
    'WikiProject Medicine: medical encyclopedia',
    'Medical articles in English from WikiProject Medicine (mdwiki.org), offline.',
  ),
  'zim-wikibooks-uk': (
    'Wikibooks in Ukrainian',
    'Textbooks and guides from the Ukrainian Wikibooks (uk.wikibooks.org), offline.',
  ),
  'zim-appropedia-en': (
    'Appropedia: water, energy, do-it-yourself solutions',
    'A wiki on simple technology for living off the grid: water purification, '
        'solar power, stoves, toilets, gardening. In English.',
  ),
  'zim-wikipedia-en-medicine': (
    'Wikipedia in English: medicine',
    'Medical articles of the English Wikipedia without images, offline.',
  ),
  'model-mamaylm-gemma-3-12b-it-q4': (
    'MamayLM 12B (PC)',
    'The Ukrainian model MamayLM v1.0 (INSAIT), based on Gemma 3 12B, the same '
        'one that passed our tests. Distributed under the Gemma Terms of Use: '
        'see NOTICE and GEMMA_TERMS_OF_USE.txt in the pack. By using the model '
        'you agree not to use it in ways prohibited by the Gemma Prohibited Use '
        'Policy (GEMMA_PROHIBITED_USE_POLICY.txt).',
  ),
  videoPackId: (
    'Video: first aid',
    'Short silent clips with subtitles: tourniquet, pressure bandage, abdominal '
        'thrusts. They open from the cards. From Wikimedia Commons, free '
        'licences, authors in CREDITS.md.',
  ),
  'zim-wikipedia-en-top': (
    'Wikipedia in English: most popular articles',
    'The most read articles of the English Wikipedia, short, offline.',
  ),
};

/// Опис пакета мовою інтерфейсу: для енциклопедій англійською з [_zimEn],
/// для решти як у каталозі.
String packDescription(PackView p) {
  final en = isEn ? _zimEn[p.id] : null;
  if (en != null) return en.$2;
  return p.description;
}
