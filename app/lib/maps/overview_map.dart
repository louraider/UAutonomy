// Оглядова карта України: межі областей без підкладки. Показується, поки
// карту області не завантажено, щоб вкладка «Карти» не була порожньою і
// свою область можна було просто натиснути. Межі приблизні й вбудовані в
// застосунок (assets/maps/ukraine_regions.json, з Natural Earth, суспільне
// надбання; див. tools/maps/build_overview.py).
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/theme.dart';

/// Межі областей: ідентифікатор області → її контури.
typedef RegionShapes = Map<String, List<List<LatLng>>>;

RegionShapes? _shapes;

/// Межі читаються один раз на весь час роботи застосунку. Зберігаємо самі
/// межі, а не Future: Future прив'язаний до зони, де його створили, і в
/// тестах наступний тест його вже не дочекався б.
Future<RegionShapes> loadRegionShapes([AssetBundle? bundle]) async =>
    _shapes ??= await _load(bundle ?? rootBundle);

Future<RegionShapes> _load(AssetBundle bundle) async {
  final raw = await bundle.loadString('assets/maps/ukraine_regions.json');
  final doc = jsonDecode(raw) as Map<String, dynamic>;
  return {
    for (final e in doc.entries)
      e.key: [
        for (final ring in e.value as List)
          [
            for (final p in ring as List)
              LatLng(
                ((p as List)[1] as num).toDouble(),
                (p[0] as num).toDouble(),
              ),
          ],
      ],
  };
}

/// Область, у межах якої лежить точка, або `null`. Межі приблизні, тож
/// біля самої границі областей можлива сусідня. Київ лежить усередині
/// Київської області: з кількох влучань беремо найменше.
String? regionIdAt(RegionShapes shapes, double lat, double lon) {
  String? best;
  var bestArea = double.infinity;
  for (final e in shapes.entries) {
    for (final ring in e.value) {
      if (!_inRing(ring, lat, lon)) continue;
      final b = LatLngBounds.fromPoints(ring);
      final area = (b.north - b.south) * (b.east - b.west);
      if (area < bestArea) {
        best = e.key;
        bestArea = area;
      }
    }
  }
  return best;
}

bool _inRing(List<LatLng> ring, double lat, double lon) {
  var inside = false;
  for (var i = 0, j = ring.length - 1; i < ring.length; j = i++) {
    final a = ring[i], b = ring[j];
    if ((a.latitude > lat) != (b.latitude > lat) &&
        lon <
            (b.longitude - a.longitude) *
                    (lat - a.latitude) /
                    (b.latitude - a.latitude) +
                a.longitude) {
      inside = !inside;
    }
  }
  return inside;
}

/// Україна цілком, з невеликим запасом по краях.
final _ukraine = LatLngBounds(
  const LatLng(44.2, 22.0),
  const LatLng(52.5, 40.4),
);

class UkraineOverviewMap extends StatefulWidget {
  const UkraineOverviewMap({
    super.key,
    required this.selected,
    required this.installed,
    required this.onTap,
  });

  /// Вибрана область, якщо є.
  final String? selected;

  /// Області, карти яких уже на пристрої.
  final Set<String> installed;

  final ValueChanged<String> onTap;

  @override
  State<UkraineOverviewMap> createState() => _UkraineOverviewMapState();
}

class _UkraineOverviewMapState extends State<UkraineOverviewMap> {
  final _hit = LayerHitNotifier<String>(null);
  late final Future<RegionShapes> _future = loadRegionShapes();

  @override
  void dispose() {
    _hit.dispose();
    super.dispose();
  }

  void _onTap() {
    final ids = _hit.value?.hitValues;
    if (ids == null || ids.isEmpty) return;
    // Київ лежить усередині Київської області й малюється останнім, тож
    // перше влучання - верхній контур, той, який людина бачить.
    widget.onTap(ids.first);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brand = BrandColors.of(context);
    return FutureBuilder<RegionShapes>(
      future: _future,
      builder: (context, snap) {
        final shapes = snap.data;
        if (shapes == null) return const SizedBox.shrink();
        Polygon<String> poly(String id, List<LatLng> ring) {
          final chosen = id == widget.selected;
          final ready = widget.installed.contains(id);
          return Polygon<String>(
            points: ring,
            hitValue: id,
            color: chosen
                ? brand.blue
                : ready
                ? brand.blue.withValues(alpha: 0.35)
                : scheme.surfaceContainerHighest,
            borderColor: chosen ? brand.blue : scheme.outline,
            borderStrokeWidth: chosen ? 1.6 : 0.8,
          );
        }

        // Київ і вибрана область - зверху, щоб їх було видно повністю.
        final order = shapes.keys.toList()
          ..sort((a, b) => _rank(a).compareTo(_rank(b)));
        return Semantics(
          label: tr('Карта областей України', 'Map of the regions of Ukraine'),
          child: FlutterMap(
            options: MapOptions(
              initialCameraFit: CameraFit.bounds(
                bounds: _ukraine,
                padding: const EdgeInsets.all(4),
              ),
              backgroundColor: Colors.transparent,
              interactionOptions: const InteractionOptions(
                flags: InteractiveFlag.none,
              ),
            ),
            children: [
              MouseRegion(
                hitTestBehavior: HitTestBehavior.deferToChild,
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  onTap: _onTap,
                  child: PolygonLayer<String>(
                    hitNotifier: _hit,
                    simplificationTolerance: 0,
                    polygons: [
                      for (final id in order)
                        for (final ring in shapes[id]!) poly(id, ring),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  int _rank(String id) => id == widget.selected
      ? 2
      : id == 'kyiv'
      ? 1
      : 0;
}
