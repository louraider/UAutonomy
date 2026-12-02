import 'package:flutter/foundation.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/downloads/download_widgets.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/maps/my_places_list.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/screens/map_night.dart';
import 'package:uautonomy/maps/poi_data.dart';
import 'package:uautonomy/maps/poi_layer.dart';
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
  });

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
  final _day = mapTheme();
  late final _night = mapTheme(night: true);

  /// Колір тла світлої теми OpenMapTiles (шар `background`) і його нічний
  /// варіант з [nightColor].
  static const _dayBackground = Color(0xFFEFEFEF);
  static const _nightBackground = Color(0xFF212121);

  /// «Мої місця»: лише з текою даних (у тестах застосунку її немає).
  late final MyPlacesStore? _store = widget.prefs == null
      ? null
      : MyPlacesStore(widget.prefs!.dir);
  List<MyPlace> _places = const [];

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
  late Set<String> _layers =
      widget.prefs?.mapLayers ??
      {
        for (final c in poiCategories)
          if (c.onByDefault) c.id,
      };

  @override
  void initState() {
    super.initState();
    widget.version.addListener(_reload);
    _places = _store?.load() ?? const [];
    _reload();
  }

  Future<void> _addPlace(LatLng at) async {
    final store = _store;
    final r = _region;
    if (store == null || r == null) return;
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
    setState(() => _places = [..._places, p]);
    store.save(_places);
  }

  double _zoomNow() {
    try {
      return _camera.camera.zoom;
    } catch (_) {
      return 15;
    }
  }

  void _removePlace(MyPlace p) {
    setState(() => _places = [..._places]..remove(p));
    _store?.save(_places);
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
          onRemove: (p) {
            _removePlace(p);
            setSheet(() {});
          },
        ),
      ),
    ),
  );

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
                onPressed: () {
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
      _select(
        keep ??
            (installed.isNotEmpty ? installed.first : chosen ?? regions.first),
      );
    });
  }

  void _select(RegionView r) {
    _region = r;
    _header = r.mapPath == null ? null : mapHeader(path: r.mapPath!);
    _pois = PoiSet.empty;
    final path = r.mapPath;
    if (path != null) {
      PoiSet.loadBeside(path).then((p) {
        if (mounted && _region?.mapPath == path) setState(() => _pois = p);
      });
    }
  }

  void _setLayers(Set<String> v) {
    setState(() => _layers = v);
    widget.prefs?.mapLayers = v;
  }

  Widget _missing(RegionView? r) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(Icons.map_outlined, size: 48),
            const SizedBox(height: 12),
            Text(
              tr(
                'Карта «${r?.title ?? ''}» ще не завантажена. '
                    'Завантажте її один раз, і вона працюватиме без інтернету. '
                    'Іншу область виберіть у списку вгорі.',
                'The map “${r == null ? '' : regionName(r.id, r.title)}” is not '
                    'downloaded yet. Download it once and it will work offline. '
                    'Choose another region in the list at the top.',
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
                tr(
                  'Інші області й усе рекомендоване в «Пакетах»',
                  'Other regions and everything recommended in “Downloads”',
                ),
              ),
            ),
            TextButton(
              onPressed: () => openReceiveFromOther(context),
              child: Text(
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
        initialCameraFit: go != null || keep != null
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
          theme: dark ? _night : _day,
          tileProviders: TileProviders({
            'openmaptiles': _PmTilesProvider(r.mapPath!, h.minZoom, h.maxZoom),
          }),
          maximumZoom: 18,
        ),
        PoiMarkers(pois: _pois, enabled: _layers),
        if (!_pois.isEmpty && _layers.isNotEmpty) const PoiZoomHint(),
        MarkerLayer(
          markers: [
            for (final p in mine)
              Marker(
                point: LatLng(p.lat, p.lng),
                width: 140,
                height: 64,
                alignment: Alignment.topCenter,
                child: GestureDetector(
                  onTap: () => _placeSheet(p),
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
                        Icon(Icons.bookmark, color: brand.blue, size: 28),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
        // TextSourceAttribution сам додає «©».
        RichAttributionWidget(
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
              Expanded(child: _regionPicker(r)),
              if (_store != null)
                IconButton(
                  tooltip: tr('Мої місця', 'My places'),
                  icon: const Icon(Icons.bookmarks_outlined),
                  onPressed: _showPlaces,
                ),
            ],
          ),
        ),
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
                    return _map(r, h);
                  },
                ),
        ),
      ],
    );
  }

  Widget _regionPicker(RegionView? r) => DropdownButton<String>(
    isExpanded: true,
    value: r?.id,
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

/// Світла тема OpenMapTiles, але з підписами з `name:latin`: tilemaker
/// кладе туди назву у вихідному письмі (кирилицею), а `name`/`name_en`
/// не заповнює. Без цього карта була б зовсім без назв.
vtr.Theme mapTheme({bool night = false}) {
  Object? fix(Object? v) => switch (v) {
    '{name}' || '{name_en}' => '{name:latin}',
    Map<String, dynamic> m => {for (final e in m.entries) e.key: fix(e.value)},
    List<dynamic> l => [for (final x in l) fix(x)],
    _ => v,
  };
  var data = fix(vtr_light.lightThemeData()) as Map<String, dynamic>;
  if (night) data = nightMapStyle(data) as Map<String, dynamic>;
  return vtr.ThemeReader().read(data);
}
