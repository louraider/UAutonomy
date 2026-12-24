import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/downloads/download_widgets.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/safe_file.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/maps/my_places_list.dart';
import 'package:uautonomy/maps/my_shelters.dart';
import 'package:uautonomy/maps/nearest.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/screens/library_screen.dart' show openCard;
import 'package:uautonomy/screens/map_night.dart';
import 'package:uautonomy/maps/poi_data.dart';
import 'package:uautonomy/maps/poi_layer.dart';
import 'package:uautonomy/maps/shared_shelters.dart';
import 'package:uautonomy/maps/overview_map.dart';
import 'package:uautonomy/src/rust/api/library.dart' show card;
import 'package:uautonomy/src/rust/api/maps.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:vector_map_tiles/vector_map_tiles.dart';
import 'package:vector_tile_renderer/vector_tile_renderer.dart' as vtr;
// ignore: implementation_imports
import 'package:vector_tile_renderer/src/themes/light_theme.dart' as vtr_light;

/// Офлайн-карти: векторні PMTiles (схема OpenMapTiles) за областями.
/// Тайли читає ядро на Rust, малює vector_map_tiles. Інтернет-тайлів
/// немає зовсім, тож карта працює однаково без зв'язку.
class MapsScreen extends StatefulWidget {
  const MapsScreen({
    super.key,
    required this.version,
    required this.onOpenPacks,
    this.prefs,
    this.locate = locateMe,
  });

  /// Як дізнатися, де людина (у тестах підміняється).
  final Locator locate;

  /// Звідси беремо область, яку людина вибрала для завантаження.
  final DownloadPrefs? prefs;

  final ValueListenable<int> version;
  final VoidCallback onOpenPacks;

  @override
  State<MapsScreen> createState() => _MapsScreenState();
}

class _MapsScreenState extends State<MapsScreen> {
  List<RegionView> _regions = const [];
  RegionView? _region;
  Future<MapHeader>? _header;

  /// Версія файлу карти вибраної області (див. [mapFileStamp]).
  String _stamp = '';
  final _themes = <String, vtr.Theme>{};

  /// Тема з власною назвою для кожної області, версії карти й світлого чи
  /// темного вигляду. vector_map_tiles зберігає намальовані тайли на диску
  /// до 30 днів під назвою теми. З однією назвою на все темна карта
  /// показувала світлі ділянки, а оновлена старі.
  vtr.Theme _theme(RegionView r, {required bool night}) {
    final id = '${r.id}-$_stamp-${night ? 'night' : 'day'}-${lang.name}';
    return _themes[id] ??= mapTheme(night: night, id: id, english: isEn);
  }

  /// Колір тла світлої теми OpenMapTiles (шар `background`) і його нічний
  /// варіант з [nightColor].
  static const _dayBackground = Color(0xFFEFEFEF);
  static const _nightBackground = Color(0xFF212121);

  /// «Мої місця»: лише з текою даних (у тестах застосунку її немає).
  late final MyPlacesStore? _store = widget.prefs == null
      ? null
      : MyPlacesStore(widget.prefs!.dir);
  List<MyPlace> _places = const [];

  final _shared = SharedShelters.instance;

  /// Новий на кожну карту (область чи тема): flutter_map бере початкову
  /// камеру лише з контролера без камери, а старий тримав би попередню
  /// область.
  MapController _camera = MapController();
  String? _cameraKey;

  /// З чого почати нову карту, якщо змінилась лише тема: те саме місце.
  (LatLng, double)? _keepView;

  /// Місце, до якого перейти, коли відкриється карта його області.
  MyPlace? _goto;

  /// Важливі місця вибраної області (укриття, лікарні, вода...).
  PoiSet _pois = PoiSet.empty;

  /// Карту відкрито, а місць у ній немає: пакет старий, до появи pois.json.
  bool _noPois = false;
  late Set<String> _layers =
      widget.prefs?.mapLayers ??
      {
        for (final c in poiCategories)
          if (c.onByDefault) c.id,
      };

  /// Де людина, коли вона шукала укриття, і що знайшли.
  LatLng? _me;
  List<NearPoi> _near = const [];

  /// Свої укриття поруч: їх показуємо першими, бо вхід уже відомий.
  List<NearMyShelter> _nearMine = const [];
  bool _locating = false;

  /// Що показати, коли відкриється карта іншої області.
  LatLngBounds? _fitTo;

  /// Коли визначено місце, якщо GPS не відповів і взято останнє відоме.
  DateTime? _fixedAt;

  /// Укриття шукали від точки, яку людина вибрала на карті, а не від GPS.
  bool _manual = false;

  /// Людина пересуває карту, щоб вибрати точку для пошуку укриття.
  bool _picking = false;

  Future<void> _findShelter() async {
    if (_locating) return;
    unawaited(_shared.sync());
    setState(() {
      _locating = true;
      _picking = false;
    });
    final at = await widget.locate();
    if (!mounted) return;
    setState(() => _locating = false);
    final lat = at.lat, lon = at.lon;
    if (lat == null || lon == null) {
      setState(_forgetPlace);
      _locateProblem(at);
      return;
    }
    await _shelterAt(lat, lon, accuracy: at.accuracy, fixedAt: at.fixedAt);
  }

  /// Стара позначка «Ви тут» після невдалої спроби вводила б в оману:
  /// людина вже в іншому місці, а карта показує попереднє.
  void _forgetPlace() {
    _me = null;
    _near = const [];
    _nearMine = const [];
    _fixedAt = null;
    _manual = false;
  }

  /// Пошук від центру карти, куди людина пересунула хрестик.
  Future<void> _searchHere() async {
    LatLng c;
    try {
      c = _camera.camera.center;
    } catch (_) {
      return;
    }
    setState(() => _picking = false);
    await _shelterAt(c.latitude, c.longitude, manual: true);
  }

  Future<void> _shelterAt(
    double lat,
    double lon, {
    double? accuracy,
    DateTime? fixedAt,
    bool manual = false,
  }) async {
    final mine = nearestMyShelters(_places, lat, lon);
    // Людина в іншій області, ніж показана карта: відкриваємо її область.
    var r = _region;
    var pois = _pois;
    if (r == null || r.mapPath == null || !insideBbox(r.bbox, lat, lon)) {
      final other = _regions
          .where((x) => x.mapPath != null && insideBbox(x.bbox, lat, lon))
          .firstOrNull;
      if (other == null) {
        setState(_forgetPlace);
        // Карти немає, але свої укриття записані словами.
        if (mine.isNotEmpty) return _showPlaces();
        await _needMap(lat, lon);
        return;
      }
      r = other;
      pois = await _loadPois(other);
      if (!mounted) return;
    } else if (pois.isEmpty) {
      pois = await _loadPois(r);
      if (!mounted) return;
    }
    if (!mounted) return;
    final near = nearestPois(pois.items, lat, lon);
    if (near.isEmpty && mine.isEmpty) {
      setState(_forgetPlace);
      showError(
        context,
        pois.isEmpty
            ? _oldMapText
            : tr(
                'Для цієї області немає даних про укриття.',
                'There is no shelter data for this region.',
              ),
      );
      return;
    }
    final me = LatLng(lat, lon);
    final fit = LatLngBounds.fromPoints([
      me,
      if (mine.isNotEmpty)
        LatLng(mine.first.place.lat, mine.first.place.lng)
      else
        LatLng(near.first.poi.lat, near.first.poi.lon),
    ]);
    setState(() {
      // Спершу область: _select прибирає позначку попередньої області.
      if (r!.id != _region?.id) {
        _select(r);
        _pois = pois;
        _noPois = false;
        _cameraKey = null;
        _fitTo = fit;
      }
      _me = me;
      _near = near;
      _nearMine = mine;
      _fixedAt = fixedAt;
      _manual = manual;
      if (!_layers.contains('shelter')) {
        _layers = {..._layers, 'shelter'};
        widget.prefs?.mapLayers = _layers;
      }
    });
    if (_fitTo == null) _fit(fit);
    _shelterSheet(accuracy);
  }

  String _minutesAgo(DateTime t) {
    final m = DateTime.now().difference(t).inMinutes;
    if (m < 1) return tr('щойно', 'just now');
    return tr('$m хв тому', '$m min ago');
  }

  void _fit(LatLngBounds b) {
    try {
      _camera.fitCamera(
        CameraFit.bounds(
          bounds: b,
          padding: const EdgeInsets.fromLTRB(48, 48, 48, 160),
          maxZoom: 17,
        ),
      );
    } catch (_) {}
  }

  /// Чи відкрита карта, на якій можна вибрати точку.
  bool get _mapShown => _region?.mapPath != null && _header != null;

  /// Для місця, де людина, карти на пристрої немає: називаємо її область і
  /// даємо завантажити карту тут же, а не шукати її в «Пакетах».
  Future<void> _needMap(double lat, double lon) async {
    final id = regionIdAt(await loadRegionShapes(), lat, lon);
    if (!mounted) return;
    final r = _regions.where((x) => x.id == id).firstOrNull;
    // Під вікном теж лишиться кнопка завантаження саме цієї області. Уже
    // відкриту карту іншої області не ховаємо.
    if (r != null && _region?.mapPath == null) setState(() => _select(r));
    final next = await showModalBottomSheet<_NeedMapNext>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _NeedMapSheet(
        region: r,
        manager: DownloadManager.instance,
        canPick: _mapShown,
      ),
    );
    if (!mounted) return;
    switch (next) {
      case _NeedMapNext.search:
        await _findShelter();
      case _NeedMapNext.pick:
        setState(() => _picking = true);
      case null:
    }
  }

  /// Місце не визначено: пояснюємо чому й даємо інший шлях до укриття,
  /// а не повідомлення, що перекриває кнопки карти.
  Future<void> _locateProblem(Located at) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              at.error ?? LocateProblem.failed.message,
              style: Theme.of(ctx).textTheme.bodyLarge,
            ),
            const SizedBox(height: 16),
            if (_mapShown)
              FilledButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  setState(() => _picking = true);
                },
                icon: const Icon(Icons.add_location_alt_outlined),
                label: Text(tr('Вибрати точку на карті', 'Choose a point')),
              ),
            // Без жодної карти й GPS не допоможе: область вибирають на карті
            // України під цим вікном.
            if (_regions.isNotEmpty && _regions.every((x) => x.mapPath == null))
              FilledButton.icon(
                onPressed: () => Navigator.of(ctx).pop(),
                icon: const Icon(Icons.map_outlined),
                label: Text(
                  tr(
                    'Вибрати область і завантажити карту',
                    'Choose a region and download its map',
                  ),
                ),
              ),
            if (_places.any((p) => p.isShelter))
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  _showPlaces();
                },
                icon: const Icon(Icons.shield_outlined),
                label: Text(tr('Мої укриття', 'My shelters')),
              ),
            if (at.needsSettings)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(ctx).pop();
                  openLocationSettings();
                },
                icon: const Icon(Icons.settings_outlined),
                label: Text(tr('Налаштування', 'Settings')),
              ),
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _findShelter();
              },
              child: Text(tr('Спробувати ще раз', 'Try again')),
            ),
          ],
        ),
      ),
    ),
  );

  /// Хрестик у центрі карти й підказка, поки людина вибирає точку.
  List<Widget> _pickOverlay() => [
    IgnorePointer(
      child: Center(
        child: Icon(
          Icons.add,
          size: 48,
          color: BrandColors.of(context).blue,
          semanticLabel: tr('Центр карти', 'Map centre'),
        ),
      ),
    ),
    Positioned(
      left: 12,
      right: 12,
      // Нижче підказки «Наблизьте карту…» шару місць.
      top: 56,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  'Пересуньте карту так, щоб хрестик був там, де ви.',
                  'Move the map so the cross is where you are.',
                ),
              ),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton(
                    onPressed: () => setState(() => _picking = false),
                    child: Text(tr('Скасувати', 'Cancel')),
                  ),
                  FilledButton(
                    onPressed: _searchHere,
                    child: Text(tr('Шукати укриття тут', 'Find shelter here')),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  ];

  Future<void> _shelterSheet(double? accuracy) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final t = Theme.of(ctx).textTheme;
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr('Найближчі укриття', 'Nearest shelters'),
                style: t.titleLarge,
              ),
              if (accuracy != null && accuracy > 100)
                Text(
                  tr(
                    'Місце визначено приблизно, з точністю до '
                        '${distanceText(accuracy)}.',
                    'Your location is approximate, accurate to '
                        '${distanceText(accuracy)}.',
                  ),
                  style: t.bodySmall,
                ),
              if (_manual)
                Text(
                  tr(
                    'Відстані від точки, яку ви вибрали на карті.',
                    'Distances are from the point you chose on the map.',
                  ),
                  style: t.bodySmall,
                ),
              if (_fixedAt case final fixedAt?)
                Text(
                  tr(
                    'GPS не відповів, тому взято місце, визначене '
                        '${_minutesAgo(fixedAt)}.',
                    'GPS did not respond, so the location found '
                        '${_minutesAgo(fixedAt)} is used.',
                  ),
                  style: t.bodySmall,
                ),
              if (_nearMine.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(tr('Ваші укриття', 'Your shelters'), style: t.titleMedium),
                for (final m in _nearMine)
                  ShelterTile(
                    place: m.place,
                    distance: '${distanceText(m.meters)} ${m.direction}',
                    onTap: () {
                      Navigator.of(ctx).pop();
                      _shelterDetails(m.place);
                    },
                  ),
                if (_near.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(tr('На карті', 'On the map'), style: t.titleMedium),
                ],
              ],
              if (_nearMine.isEmpty && shelterDataSparse(_near))
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Theme.of(ctx).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    tr(
                      'Поруч немає укриттів, про які ми знаємо. Для вашої '
                          'місцевості відкритих даних мало, тож справжнє '
                          'укриття може бути ближче. Шукайте знаки «Укриття», '
                          'питайте сусідів. Що робити, якщо укриття немає, '
                          'є в картці «Повітряна тривога, а ви вдома».',
                      'We know of no shelters nearby. There is little open '
                          'data for your area, so a real shelter may be '
                          'closer. Look for “Укриття” signs and ask '
                          'neighbours. What to do without a shelter is in '
                          'the card “Air raid alert while you are at home”.',
                    ),
                    style: t.bodyMedium?.copyWith(
                      color: Theme.of(ctx).colorScheme.onErrorContainer,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              for (final (i, n) in _near.indexed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CircleAvatar(child: Text('${i + 1}')),
                  title: Text(
                    '${distanceText(n.meters)} ${n.direction}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [
                      if (n.poi.name.isNotEmpty) n.poi.name,
                      if (n.poi.kind.isNotEmpty && n.poi.kind != n.poi.name)
                        n.poi.kind,
                      if (n.poi.address.isNotEmpty) n.poi.address,
                      if (n.poi.note.isNotEmpty) n.poi.note,
                    ].join('\n'),
                  ),
                  isThreeLine: true,
                  onTap: () {
                    Navigator.of(ctx).pop();
                    _fit(
                      LatLngBounds.fromPoints([
                        _me!,
                        LatLng(n.poi.lat, n.poi.lon),
                      ]),
                    );
                  },
                ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Відстань по прямій. Дані з відкритих джерел можуть бути '
                      'застарілими: дорогою дивіться на знаки «Укриття».',
                  'Straight-line distance. Open data may be out of date: on '
                      'the way, look for “Укриття” (shelter) signs.',
                ),
                style: t.bodySmall,
              ),
            ],
          ),
        ),
      );
    },
  );

  @override
  void initState() {
    super.initState();
    widget.version.addListener(_reload);
    nearestShelterRequest.addListener(_onShelterRequest);
    myPlacesRequest.addListener(_onPlacesRequest);
    _shared.version.addListener(_onShared);
    unawaited(_shared.sync());
    _places = _store?.load() ?? const [];
    _reload();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onShelterRequest();
      _onPlacesRequest();
    });
  }

  void _onPlacesRequest() {
    if (!myPlacesRequest.value || !mounted) return;
    myPlacesRequest.value = false;
    _showPlaces();
  }

  void _onShelterRequest() {
    if (!nearestShelterRequest.value || !mounted) return;
    nearestShelterRequest.value = false;
    _findShelter();
  }

  void _zoom(double by) {
    try {
      final c = _camera.camera;
      _camera.move(c.center, (c.zoom + by).clamp(5, 18));
    } catch (_) {}
  }

  Future<void> _addPlace(LatLng at) async {
    final store = _store;
    final r = _region;
    if (store == null || r == null) return;
    final kind = await askPlaceKind(context);
    if (kind == null || !mounted) return;
    if (kind == NewPlaceKind.shelter) {
      return _editShelter(
        MyPlace(
          name: '',
          lat: at.latitude,
          lng: at.longitude,
          zoom: _zoomNow(),
          region: r.id,
          savedAt: DateTime.now(),
        ),
      );
    }
    final name = await askPlaceName(context);
    if (name == null || name.isEmpty || !mounted) return;
    final p = MyPlace(
      name: name,
      lat: at.latitude,
      lng: at.longitude,
      zoom: _zoomNow(),
      region: r.id,
      savedAt: DateTime.now(),
    );
    final next = [..._places, p];
    // Не збереглося: не показуємо позначку, яка зникне після перезапуску.
    if (!store.save(next)) return showSaveFailed(context);
    setState(() => _places = next);
  }

  /// Форма укриття. Уже збережене замінюється, нове додається в кінець.
  Future<void> _editShelter(MyPlace p) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          ShelterForm(place: p, onSave: (next) => _replacePlace(p, next)),
    ),
  );

  bool _replacePlace(MyPlace old, MyPlace next) {
    final all = _places.contains(old)
        ? [for (final x in _places) identical(x, old) ? next : x]
        : [..._places, next];
    if (_store?.save(all) != true) {
      showSaveFailed(context);
      return false;
    }
    setState(() {
      _places = all;
      _nearMine = const [];
    });
    // Поділену точку, яку людина знову перевірила, підтверджуємо й для всіх.
    final was = old.shelter, now = next.shelter;
    if (now != null && now.shared && now.checkedAt != was?.checkedAt) {
      _shared.vote(next.lat, next.lng, ShelterVote.open);
    }
    return true;
  }

  /// Укриття з карти. Якщо воно вже збережене, відкриваємо наявний запис, а
  /// не створюємо другий такий самий.
  void _saveShelterPoi(Poi p) {
    final r = _region;
    if (r == null) return;
    final old = _places
        .where(
          (x) => x.isShelter && distanceMeters(x.lat, x.lng, p.lat, p.lon) < 5,
        )
        .firstOrNull;
    final name = p.address.isNotEmpty ? p.address : p.title;
    _editShelter(
      old ??
          MyPlace(
            name: name.characters.take(60).toString(),
            lat: p.lat,
            lng: p.lon,
            zoom: 17,
            region: r.id,
            savedAt: DateTime.now(),
          ),
    );
  }

  Future<void> _share(MyPlace p) async {
    final s = p.shelter;
    if (s == null || !await confirmShareShelter(context) || !mounted) return;
    // Спершу запис на пристрої: інакше позначку не можна було б відкликати.
    final next = p.withShelter(p.name, s.copyWith(shared: true));
    if (!_replacePlace(p, next)) return;
    if (!_shared.vote(p.lat, p.lng, ShelterVote.open)) {
      _replacePlace(next, p);
      return showSaveFailed(context);
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Дякуємо. Якщо зв’язку немає, позначка піде, щойно він з’явиться.',
            'Thank you. If you are offline, the mark will be sent once you '
                'are back online.',
          ),
        ),
      ),
    );
  }

  void _unshare(MyPlace p) {
    final s = p.shelter;
    if (s == null) return;
    if (!_shared.vote(p.lat, p.lng, ShelterVote.none)) {
      return showSaveFailed(context);
    }
    _replacePlace(p, p.withShelter(p.name, s.copyWith(shared: false)));
  }

  Future<void> _shelterDetails(MyPlace p) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      void then(VoidCallback f) {
        Navigator.of(ctx).pop();
        f();
      }

      return SafeArea(
        child: ShelterDetails(
          place: p,
          onShow: () => then(() => _goToPlace(p)),
          onChecked: () => then(() {
            final s = p.shelter ?? const ShelterNotes();
            _replacePlace(
              p,
              p.withShelter(p.name, s.copyWith(checkedAt: DateTime.now())),
            );
          }),
          onEdit: () => then(() => _editShelter(p)),
          onShare: _shared.allowedIn(p.region)
              ? () => then(() => _share(p))
              : null,
          onUnshare: _shared.enabled ? () => then(() => _unshare(p)) : null,
          onRemove: () async {
            if (!await confirmRemovePlace(ctx, p) || !ctx.mounted) return;
            then(() => _removePlace(p));
          },
        ),
      );
    },
  );

  double _zoomNow() {
    try {
      return _camera.camera.zoom;
    } catch (_) {
      return 15;
    }
  }

  void _removePlace(MyPlace p) {
    final next = [..._places]..remove(p);
    if (_store?.save(next) == false) return showSaveFailed(context);
    setState(() => _places = next);
    if (p.shelter?.shared ?? false) {
      _shared.vote(p.lat, p.lng, ShelterVote.none);
    }
  }

  void _goToPlace(MyPlace p) {
    if (p.region == _region?.id && _region?.mapPath != null) {
      try {
        _camera.move(LatLng(p.lat, p.lng), p.zoom);
        return;
      } catch (_) {
        // Карта ще не намалювалась: перейдемо, щойно відкриється.
      }
    }
    final r = _regions
        .where((x) => x.id == p.region && x.mapPath != null)
        .firstOrNull;
    if (r == null) {
      showError(
        context,
        tr(
          'Карта цієї області ще не завантажена.',
          'The map of this region is not downloaded yet.',
        ),
      );
      return;
    }
    setState(() {
      _goto = p;
      _cameraKey = null;
      _select(r);
    });
  }

  String _regionTitle(String id) => regionName(
    id,
    _regions.where((r) => r.id == id).firstOrNull?.title ?? id,
  );

  Future<void> _showPlaces() => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: StatefulBuilder(
        builder: (ctx, setSheet) => MyPlacesList(
          places: _places,
          regionTitle: _regionTitle,
          onGo: (p) {
            Navigator.of(ctx).pop();
            _goToPlace(p);
          },
          onOpen: (p) {
            Navigator.of(ctx).pop();
            _shelterDetails(p);
          },
          onRemove: (p) async {
            if (!await confirmRemovePlace(ctx, p) || !ctx.mounted) return;
            _removePlace(p);
            setSheet(() {});
          },
        ),
      ),
    ),
  );

  /// Пошук укриття, лікарні, аптеки за назвою чи адресою.
  Future<void> _searchPlaces() async {
    final picked = await showModalBottomSheet<Poi>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => _PoiSearch(pois: _pois),
    );
    if (picked == null || !mounted) return;
    if (!_layers.contains(picked.category)) {
      _setLayers({..._layers, picked.category});
    }
    try {
      _camera.move(LatLng(picked.lat, picked.lon), 17);
    } catch (_) {}
    showPoiDetails(
      context,
      picked,
      source: _pois.sources[picked.source],
      onSaveShelter: _store == null ? null : _saveShelterPoi,
    );
  }

  Future<void> _placeSheet(MyPlace p) => showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.name, style: Theme.of(ctx).textTheme.titleLarge),
            Text(tr('Збережено ${p.savedText}', 'Saved ${p.savedText}')),
            const SizedBox(height: 8),
            Text(myPlacesNote, style: Theme.of(ctx).textTheme.bodySmall),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () async {
                  if (!await confirmRemovePlace(ctx, p) || !ctx.mounted) return;
                  Navigator.of(ctx).pop();
                  _removePlace(p);
                },
                icon: const Icon(Icons.delete_outline),
                label: Text(tr('Видалити', 'Delete')),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  @override
  void dispose() {
    widget.version.removeListener(_reload);
    nearestShelterRequest.removeListener(_onShelterRequest);
    myPlacesRequest.removeListener(_onPlacesRequest);
    _shared.version.removeListener(_onShared);
    super.dispose();
  }

  void _reload() {
    final regions = mapRegions();
    final installed = regions.where((r) => r.mapPath != null).toList();
    setState(() {
      _regions = regions;
      // Лишаємо вибрану область, лише якщо вона встановлена (або нічого не
      // встановлено): після встановлення Києва карта відкривається на Києві,
      // а не на першій у списку невстановленій Вінницькій.
      final keep = _region == null
          ? null
          : (installed.isEmpty ? regions : installed)
                .where((r) => r.id == _region!.id)
                .firstOrNull;
      // Нічого не встановлено: показуємо область, яку людина вибрала
      // (а не першу за абеткою Вінницьку), з кнопкою завантаження.
      final preferred = widget.prefs?.region;
      final chosen = regions.where((r) => r.id == preferred).firstOrNull;
      final next = keep ?? (installed.isNotEmpty ? installed.first : chosen);
      // Нічого не встановлено й область не вибрано: просимо вибрати, а не
      // відкриваємо першу за абеткою Вінницьку.
      if (next == null) {
        _region = null;
        _header = null;
        _pois = PoiSet.empty;
      } else {
        _select(next);
      }
    });
  }

  void _select(RegionView r) {
    if (r.id != _region?.id) {
      // «Ви тут» і список укриттів належали іншій області.
      _me = null;
      _near = const [];
      _nearMine = const [];
      _fixedAt = null;
      _manual = false;
      _picking = false;
    }
    _region = r;
    _header = r.mapPath == null ? null : mapHeader(path: r.mapPath!);
    _stamp = r.mapPath == null ? '' : mapFileStamp(r.mapPath!);
    _pois = PoiSet.empty;
    _noPois = false;
    final path = r.mapPath;
    if (path != null) {
      _loadPois(r).then((p) {
        if (!mounted || _region?.mapPath != path) return;
        setState(() {
          _pois = p;
          _noPois = p.isEmpty;
        });
      });
    }
  }

  /// Місця з пакета карти разом із точками, які позначили користувачі.
  Future<PoiSet> _loadPois(RegionView r) async =>
      _shared.addTo(await PoiSet.loadBeside(r.mapPath!), r.bbox);

  /// Прийшов новий список від користувачів: оновлюємо значки на карті.
  void _onShared() {
    final r = _region;
    if (r?.mapPath == null) return;
    _loadPois(r!).then((p) {
      if (mounted && _region?.mapPath == r.mapPath) setState(() => _pois = p);
    });
  }

  static String get _oldMapText => tr(
    'У цій карті немає укриттів, лікарень та інших місць. Завантажте '
        'свіжу версію в «Пакетах».',
    'This map has no shelters, hospitals or other places. Download the '
        'latest version in “Downloads”.',
  );

  Widget _oldMapNotice() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 4, 8, 8),
    child: Row(
      children: [
        Icon(
          Icons.info_outline,
          size: 20,
          color: BrandColors.of(context).muted,
        ),
        const SizedBox(width: 8),
        Expanded(child: Text(_oldMapText)),
        TextButton(
          onPressed: widget.onOpenPacks,
          child: Text(tr('Пакети', 'Downloads')),
        ),
      ],
    ),
  );

  void _setLayers(Set<String> v) {
    setState(() => _layers = v);
    widget.prefs?.mapLayers = v;
  }

  // Поки карту не завантажено, показуємо обриси областей: свою можна
  // натиснути, а не шукати в списку з 26 назв.
  Widget _missing(RegionView? r) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(
              aspectRatio: 1.45,
              child: UkraineOverviewMap(
                selected: r?.id,
                installed: {
                  for (final x in _regions)
                    if (x.mapPath != null) x.id,
                },
                onTap: (id) {
                  final hit = _regions.where((x) => x.id == id).firstOrNull;
                  if (hit != null) setState(() => _select(hit));
                },
              ),
            ),
            if (_regions.any((x) => x.mapPath != null))
              Text(
                tr(
                  'Блідо-синім позначено вже завантажені області.',
                  'Regions already downloaded are pale blue.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 12),
            if (r != null)
              Text(
                regionName(r.id, r.title),
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
            const SizedBox(height: 4),
            Text(
              r == null
                  ? tr(
                      'Натисніть свою область на карті або виберіть її у '
                          'списку вгорі. Її карту достатньо завантажити один '
                          'раз, і вона працюватиме без інтернету.',
                      'Tap your region on the map or choose it in the list at '
                          'the top. Download its map once and it will work '
                          'offline.',
                    )
                  : tr(
                      'Карту цієї області ще не завантажено. Завантажте її '
                          'один раз, і вона працюватиме без інтернету. Іншу '
                          'область можна натиснути на карті.',
                      'This region’s map is not downloaded yet. Download it '
                          'once and it will work offline. Tap the map to '
                          'choose another region.',
                    ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            if (r != null)
              PackDownloadPanel(
                key: ValueKey('map-${r.id}'),
                manager: DownloadManager.instance,
                find: (m) => m.mapFor(r.id),
                label: tr('карту', 'map'),
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: widget.onOpenPacks,
              child: Text(
                textAlign: TextAlign.center,
                tr(
                  'Інші області й усе рекомендоване в «Пакетах»',
                  'Other regions and everything recommended in “Downloads”',
                ),
              ),
            ),
            TextButton(
              onPressed: () => openReceiveFromOther(context),
              child: Text(
                textAlign: TextAlign.center,
                tr(
                  'Немає інтернету? Отримати з іншого пристрою',
                  'No internet? Get it from another device',
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _map(RegionView r, MapHeader h) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Карти, зібрані tilemaker, не мають меж у заголовку: беремо межі області.
    final b = h.bounds.length == 4 ? h.bounds : r.bbox;
    final bounds = LatLngBounds(LatLng(b[1], b[0]), LatLng(b[3], b[2]));
    final go = _goto?.region == r.id ? _goto : null;
    if (go != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _goto = null);
    }
    final key = '${r.id}-$dark';
    if (_cameraKey != key) {
      // Змінилась лише тема: лишаємо видиме місце, а не масштаб області.
      final sameRegion = _cameraKey?.startsWith('${r.id}-') ?? false;
      _keepView = null;
      if (sameRegion) {
        try {
          final c = _camera.camera;
          _keepView = (c.center, c.zoom);
        } catch (_) {}
      }
      final old = _camera;
      // Стара карта зникне в цьому ж кадрі; контролер прибираємо після.
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      _camera = MapController();
      _cameraKey = key;
    }
    final fitTo = _fitTo;
    if (fitTo != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _fitTo = null);
    }
    final keep = go == null ? _keepView : null;
    final brand = BrandColors.of(context);
    final mine = [
      for (final p in _places)
        if (p.region == r.id) p,
    ];
    return FlutterMap(
      key: ValueKey(key),
      mapController: _camera,
      options: MapOptions(
        initialCameraFit: fitTo != null
            ? CameraFit.bounds(
                bounds: fitTo,
                padding: const EdgeInsets.fromLTRB(48, 48, 48, 160),
                maxZoom: 17,
              )
            : go != null || keep != null
            ? null
            : CameraFit.bounds(
                bounds: bounds,
                padding: const EdgeInsets.all(8),
              ),
        initialCenter: go != null
            ? LatLng(go.lat, go.lng)
            : keep?.$1 ?? bounds.center,
        initialZoom: go?.zoom ?? keep?.$2 ?? 13,
        // Довгий дотик на телефоні, права кнопка миші на ПК: своє місце.
        onLongPress: _store == null ? null : (_, at) => _addPlace(at),
        onSecondaryTap: _store == null ? null : (_, at) => _addPlace(at),
        minZoom: 5,
        maxZoom: 18,
        // Обмежуємо центр, а не весь видимий прямокутник: з
        // CameraConstraint.contain область, меншу за вікно (Київ на ПК),
        // неможливо «вмістити», і карта відкидала будь-який рух чи масштаб.
        cameraConstraint: CameraConstraint.containCenter(bounds: bounds),
        // Поза областю тайлів немає: тло як у теми, а не сіра шахівниця.
        backgroundColor: dark ? _nightBackground : _dayBackground,
        interactionOptions: const InteractionOptions(
          flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
        ),
      ),
      children: [
        VectorTileLayer(
          theme: _theme(r, night: dark),
          tileProviders: TileProviders({
            'openmaptiles': _PmTilesProvider(r.mapPath!, h.minZoom, h.maxZoom),
          }),
          maximumZoom: 18,
        ),
        PoiMarkers(
          pois: _pois,
          enabled: _layers,
          onSaveShelter: _store == null ? null : _saveShelterPoi,
        ),
        if (!_pois.isEmpty && _layers.isNotEmpty) const PoiZoomHint(),
        if (_me case final me?)
          MarkerLayer(
            markers: [
              Marker(
                point: me,
                width: 28,
                height: 28,
                child: Semantics(
                  label: _manual
                      ? tr('Вибрана точка', 'Chosen point')
                      : tr('Ви тут', 'You are here'),
                  child: Container(
                    decoration: BoxDecoration(
                      color: brand.blue,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 3),
                      boxShadow: const [
                        BoxShadow(blurRadius: 4, color: Colors.black38),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            for (final p in mine)
              Marker(
                point: LatLng(p.lat, p.lng),
                width: 140,
                height: 64,
                alignment: Alignment.topCenter,
                child: GestureDetector(
                  onTap: () =>
                      p.isShelter ? _shelterDetails(p) : _placeSheet(p),
                  child: Semantics(
                    button: true,
                    label: tr('Моє місце: ${p.name}', 'My place: ${p.name}'),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: brand.surface,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: brand.blue),
                          ),
                          child: Text(
                            p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: brand.ink,
                            ),
                          ),
                        ),
                        Icon(
                          p.isShelter ? Icons.shield : Icons.bookmark,
                          color: brand.blue,
                          size: 28,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        // TextSourceAttribution сам додає «©».
        RichAttributionWidget(
          // Типове тло біле, а текст у темній темі світлий.
          popupBackgroundColor: brand.surface,
          // Типові кнопки мають англійську підказку «Attributions» і чорну
          // іконку, невидиму на нічній карті.
          openButton: (context, open) => IconButton(
            onPressed: open,
            tooltip: tr('Джерела даних карти', 'Map data sources'),
            icon: Icon(Icons.info_outlined, color: brand.ink),
          ),
          closeButton: (context, close) => IconButton(
            onPressed: close,
            tooltip: tr('Закрити', 'Close'),
            icon: Icon(Icons.cancel_outlined, color: brand.ink),
          ),
          attributions: [
            TextSourceAttribution(
              tr('учасники OpenStreetMap', 'OpenStreetMap contributors'),
            ),
            // Укриття з відкритих даних громад (CC BY вимагає зазначення).
            for (final s in _pois.officialSources)
              TextSourceAttribution(s.credit, prependCopyright: false),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final r = _region;
    return Column(
      children: [
        TabHeader(title: tr('Карти', 'Maps')),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
          child: Row(
            children: [
              // На ПК список не тягнеться на все вікно.
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 480),
                    child: _regionPicker(r),
                  ),
                ),
              ),
              if (!_pois.isEmpty)
                IconButton(
                  tooltip: tr('Знайти на карті', 'Search the map'),
                  icon: const Icon(Icons.search),
                  onPressed: _searchPlaces,
                ),
              if (_store != null)
                IconButton(
                  tooltip: tr('Мої укриття й місця', 'My shelters and places'),
                  icon: const Icon(Icons.bookmarks_outlined),
                  onPressed: _showPlaces,
                ),
            ],
          ),
        ),
        if (_noPois) _oldMapNotice(),
        if (!_pois.isEmpty)
          PoiFilterBar(pois: _pois, enabled: _layers, onChanged: _setLayers),
        Expanded(
          child: r == null || _header == null
              ? _missing(r)
              : FutureBuilder<MapHeader>(
                  key: ValueKey(r.id),
                  future: _header,
                  builder: (context, snap) {
                    if (snap.hasError) {
                      return Center(
                        child: Text(
                          tr(
                            'Не вдалося відкрити карту: ${snap.error}',
                            'Could not open the map: ${snap.error}',
                          ),
                        ),
                      );
                    }
                    final h = snap.data;
                    if (h == null) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (!h.vector) {
                      return Center(
                        child: Text(
                          tr(
                            'Цей файл карти не векторний (потрібен MVT).',
                            'This map file is not a vector map (MVT is required).',
                          ),
                        ),
                      );
                    }
                    return Stack(
                      children: [
                        Positioned.fill(child: _map(r, h)),
                        // Масштаб кнопками: мишею на ПК і тим, кому важко
                        // зводити пальці.
                        Positioned(
                          right: 12,
                          bottom: 72,
                          child: Column(
                            children: [
                              IconButton.filledTonal(
                                tooltip: tr('Наблизити', 'Zoom in'),
                                onPressed: () => _zoom(1),
                                icon: const Icon(Icons.add),
                              ),
                              const SizedBox(height: 8),
                              IconButton.filledTonal(
                                tooltip: tr('Віддалити', 'Zoom out'),
                                onPressed: () => _zoom(-1),
                                icon: const Icon(Icons.remove),
                              ),
                            ],
                          ),
                        ),
                        if (_picking) ..._pickOverlay(),
                        if (!_picking)
                          Positioned(
                            left: 12,
                            // Великий шрифт розтягує кнопку на всю ширину:
                            // тоді вона стоїть вище за підпис карти.
                            bottom:
                                MediaQuery.textScalerOf(context).scale(16) > 20
                                ? 72
                                : 16,
                            child: FloatingActionButton.extended(
                              heroTag: 'nearest-shelter',
                              onPressed: _locating ? null : _findShelter,
                              icon: _locating
                                  ? const SizedBox.square(
                                      dimension: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.near_me),
                              label: Text(
                                _locating
                                    ? tr('Визначаю, де ви…', 'Finding you…')
                                    : tr(
                                        'Найближче укриття',
                                        'Nearest shelter',
                                      ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }

  // Вигляд як у поля пошуку на «Довідці»: раніше тут була сіра лінія
  // підкреслення, єдина така в застосунку.
  Widget _regionPicker(RegionView? r) => DecoratedBox(
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surfaceContainerLowest,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: DropdownButtonHideUnderline(child: _regionDropdown(r)),
    ),
  );

  Widget _regionDropdown(RegionView? r) => DropdownButton<String>(
    isExpanded: true,
    borderRadius: BorderRadius.circular(14),
    value: r?.id,
    hint: Text(tr('Виберіть область', 'Choose a region')),
    items: [
      for (final x in _regions)
        DropdownMenuItem(
          value: x.id,
          child: Text(
            x.mapPath == null
                ? '${regionName(x.id, x.title)} (${tr('не завантажено', 'not downloaded')})'
                : regionName(x.id, x.title),
          ),
        ),
    ],
    onChanged: (id) =>
        setState(() => _select(_regions.firstWhere((x) => x.id == id))),
  );
}

class _PmTilesProvider extends VectorTileProvider {
  _PmTilesProvider(this.path, this.minimumZoom, this.maximumZoom);

  final String path;

  @override
  final int minimumZoom;

  @override
  final int maximumZoom;

  @override
  TileOffset get tileOffset => TileOffset.DEFAULT;

  @override
  Future<Uint8List> provide(TileIdentity tile) async {
    final data = await mapTile(path: path, z: tile.z, x: tile.x, y: tile.y);
    if (data == null) {
      throw ProviderException(
        message: 'немає тайла ${tile.z}/${tile.x}/${tile.y}',
        statusCode: 404,
        retryable: Retryable.none,
      );
    }
    return data;
  }
}

/// Розмір і час зміни файлу карти. Оновлений пакет лежить за тим самим
/// шляхом, тож нову версію видно лише так.
String mapFileStamp(String path) {
  final s = File(path).statSync();
  return '${s.size}-${s.modified.millisecondsSinceEpoch}';
}

/// Світла тема OpenMapTiles, але з підписами з `name:latin`: tilemaker
/// кладе туди назву у вихідному письмі (кирилицею), а `name`/`name_en`
/// не заповнює. Без цього карта була б зовсім без назв.
/// `english`: англійська назва з OpenStreetMap (`name:en`, є в картах,
/// зібраних після 2026-12-22), а де її немає, то кирилицею.
vtr.Theme mapTheme({
  bool night = false,
  required String id,
  bool english = false,
}) {
  final label = english
      ? [
          'coalesce',
          ['get', 'name:en'],
          ['get', 'name:latin'],
        ]
      : '{name:latin}';
  Object? fix(Object? v) => switch (v) {
    '{name}' || '{name_en}' => label,
    Map<String, dynamic> m => {for (final e in m.entries) e.key: fix(e.value)},
    List<dynamic> l => [for (final x in l) fix(x)],
    _ => v,
  };
  var data = fix(vtr_light.lightThemeData()) as Map<String, dynamic>;
  if (night) data = nightMapStyle(data) as Map<String, dynamic>;
  data['id'] = id;
  return vtr.ThemeReader().read(data);
}

enum _NeedMapNext { search, pick }

/// «Укриття» натиснуто там, для чого карти ще немає.
class _NeedMapSheet extends StatelessWidget {
  const _NeedMapSheet({
    required this.region,
    required this.manager,
    required this.canPick,
  });

  /// Область, де людина, або `null`, якщо місце визначилося поза Україною:
  /// так буває й тоді, коли GPS глушать чи підміняють.
  final RegionView? region;
  final DownloadManager manager;

  /// Чи відкрита карта, на якій можна вибрати точку самому.
  final bool canPick;

  @override
  Widget build(BuildContext context) {
    final r = region;
    final text = Theme.of(context).textTheme;
    final name = r == null ? '' : regionName(r.id, r.title);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              r == null
                  ? tr(
                      'Телефон показує місце поза Україною',
                      'Your phone shows a place outside Ukraine',
                    )
                  : tr('Потрібна карта: $name', 'Map needed: $name'),
              style: text.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              r == null
                  ? tr(
                      'Коли GPS глушать, місце буває хибним. Якщо ви в '
                          'Україні, виберіть свою область або точку на карті '
                          'самі.',
                      'When GPS is jammed, the location can be wrong. If you '
                          'are in Ukraine, choose your region or a point on '
                          'the map yourself.',
                    )
                  : tr(
                      'Укриття поруч застосунок шукає на карті області, а її '
                          'ще не завантажено. Після завантаження пошук '
                          'працюватиме й без інтернету.',
                      'The app looks for shelters on the region’s map, which '
                          'is not downloaded yet. Once it is, the search '
                          'works offline too.',
                    ),
              style: text.bodyLarge,
            ),
            const SizedBox(height: 16),
            if (r == null) ...[
              FilledButton.icon(
                onPressed: () =>
                    Navigator.of(context)
                        .pop(canPick ? _NeedMapNext.pick : null),
                icon: const Icon(Icons.map_outlined),
                label: Text(
                  canPick
                      ? tr('Вибрати точку на карті', 'Choose a point')
                      : tr('Вибрати область', 'Choose a region'),
                ),
              ),
              const SizedBox(height: 16),
            ] else ...[
              ListenableBuilder(
                listenable: manager,
                builder: (context, _) {
                  final p = manager.mapFor(r.id);
                  if (p == null || !manager.isInstalled(p.id)) {
                    return PackDownloadPanel(
                      manager: manager,
                      find: (m) => m.mapFor(r.id),
                      label: tr('карту', 'map'),
                    );
                  }
                  return FilledButton.icon(
                    onPressed: () =>
                        Navigator.of(context).pop(_NeedMapNext.search),
                    icon: const Icon(Icons.near_me),
                    label: Text(tr('Знайти укриття', 'Find a shelter')),
                  );
                },
              ),
              const SizedBox(height: 16),
            ],
            Text(
              tr(
                'Якщо тривога вже триває, не чекайте на карту.',
                'If an air raid alert is on now, do not wait for the map.',
              ),
              style: text.bodyLarge,
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: () {
                final c = card(id: 'cp-two-walls');
                if (c != null) openCard(context, c);
              },
              icon: const Icon(Icons.shield_outlined),
              label: Text(tr('Правило двох стін', 'The two-wall rule')),
            ),
          ],
        ),
      ),
    );
  }
}

class _PoiSearch extends StatefulWidget {
  const _PoiSearch({required this.pois});

  final PoiSet pois;

  @override
  State<_PoiSearch> createState() => _PoiSearchState();
}

class _PoiSearchState extends State<_PoiSearch> {
  List<Poi> _found = const [];
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                autofocus: true,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: tr(
                    'Укриття, лікарня, аптека, вулиця…',
                    'Shelter, hospital, pharmacy, street…',
                  ),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (q) => setState(() {
                  _q = q;
                  _found = searchPois(widget.pois.items, q);
                }),
              ),
            ),
            Expanded(
              child: _q.trim().length >= 2 && _found.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(
                        tr(
                          'Нічого не знайшлося. Спробуйте назву вулиці або '
                              'вид місця: «укриття», «аптека».',
                          'Nothing found. Try a street name or a kind of '
                              'place: “shelter”, “pharmacy”.',
                        ),
                      ),
                    )
                  : ListView(
                      children: [
                        for (final p in _found)
                          ListTile(
                            leading: Icon(
                              poiCategory(p.category)?.icon ?? Icons.place,
                              color: poiCategory(p.category)?.color,
                            ),
                            title: Text(
                              p.name.isNotEmpty
                                  ? p.name
                                  : p.kind.isNotEmpty
                                  ? p.kind
                                  : poiCategory(p.category)?.label ?? '',
                            ),
                            subtitle: p.address.isEmpty
                                ? null
                                : Text(p.address),
                            onTap: () => Navigator.of(context).pop(p),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
