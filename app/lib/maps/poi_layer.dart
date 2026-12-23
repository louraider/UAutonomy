import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/poi_data.dart';
import 'package:uautonomy/maps/shared_shelters.dart';
import 'package:uautonomy/safe_file.dart';
import 'package:uautonomy/theme.dart';

/// З якого масштабу видно значки. Далі тисячі точок злилися б у пляму.
const poiMinZoom = 12.0;

/// Значки важливих місць. Кладеться в `children` FlutterMap: перебудовується
/// разом із камерою і малює лише те, що у видимій частині карти.
class PoiMarkers extends StatelessWidget {
  const PoiMarkers({
    super.key,
    required this.pois,
    required this.enabled,
    this.onSaveShelter,
  });

  final PoiSet pois;
  final Set<String> enabled;

  /// «Додати в мої укриття» в картці укриття.
  final void Function(Poi p)? onSaveShelter;

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    if (pois.isEmpty || enabled.isEmpty || camera.zoom < poiMinZoom) {
      return const SizedBox.shrink();
    }
    final b = camera.visibleBounds;
    final items = pois.visible(
      enabled: enabled,
      west: b.west,
      south: b.south,
      east: b.east,
      north: b.north,
    );
    final size = camera.zoom >= 15 ? 34.0 : 28.0;
    return MarkerLayer(
      // Найважливіші (укриття) малюються останніми, тобто зверху.
      markers: [
        for (final p in items.reversed)
          Marker(
            point: LatLng(p.lat, p.lon),
            width: size,
            height: size,
            child: PoiIcon(
              poi: p,
              size: size,
              onTap: () => showPoiDetails(
                context,
                p,
                source: pois.sources[p.source],
                onSaveShelter: onSaveShelter,
              ),
            ),
          ),
      ],
    );
  }
}

class PoiIcon extends StatelessWidget {
  const PoiIcon({super.key, required this.poi, this.size = 28, this.onTap});

  final Poi poi;
  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = poiCategory(poi.category)!;
    return Semantics(
      button: true,
      label: '${c.label}: ${poi.title}',
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: c.color,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [
              BoxShadow(blurRadius: 3, color: Color(0x55000000)),
            ],
          ),
          // Метро - теж укриття, але значок поїзда, щоб їх розрізняти.
          child: Icon(
            poi.kind == 'Станція метро' ? Icons.subway : c.icon,
            size: size * 0.58,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// Рядок фільтрів над картою: який вид місць показувати.
class PoiFilterBar extends StatelessWidget {
  const PoiFilterBar({
    super.key,
    required this.pois,
    required this.enabled,
    required this.onChanged,
  });

  final PoiSet pois;
  final Set<String> enabled;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final counts = pois.counts;
    final cats = poiCategories.where((c) => (counts[c.id] ?? 0) > 0);
    // Смуга росте разом із текстом, інакше за 200 % чипи обрізаються знизу.
    final line = MediaQuery.textScalerOf(context).scale(14) * 1.43;
    return SizedBox(
      height: math.max(48, line + 28),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        children: [
          for (final c in cats)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: FilterChip(
                avatar: Icon(c.icon, size: 18, color: c.color),
                // Тема чипів не задає шрифт: без нього підпис бере системний.
                label: Text(
                  c.label,
                  style: const TextStyle(fontFamily: textFont),
                ),
                tooltip: '${c.label}: ${counts[c.id]}',
                selected: enabled.contains(c.id),
                showCheckmark: false,
                onSelected: (on) => onChanged(
                  on ? {...enabled, c.id} : ({...enabled}..remove(c.id)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Підказка поверх карти, коли значки сховані через малий масштаб.
class PoiZoomHint extends StatelessWidget {
  const PoiZoomHint({super.key});

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    if (camera.zoom >= poiMinZoom) return const SizedBox.shrink();
    final b = BrandColors.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: b.surface.withValues(alpha: 0.92),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              tr(
                'Наблизьте карту, щоб побачити укриття, лікарні та інші місця',
                'Zoom in to see shelters, hospitals and other places',
              ),
              style: TextStyle(color: b.ink, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showPoiDetails(
  BuildContext context,
  Poi p, {
  PoiSource? source,
  void Function(Poi p)? onSaveShelter,
}) {
  final c = poiCategory(p.category)!;
  final shared = c.id == 'shelter'
      ? SharedShelters.instance.near(p.lat, p.lon)
      : null;
  final coords = '${p.lat.toStringAsFixed(5)}, ${p.lon.toStringAsFixed(5)}';
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) {
      final b = BrandColors.of(context);
      Widget row(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: b.muted),
            const SizedBox(width: 10),
            Expanded(child: SelectableText(text)),
          ],
        ),
      );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  PoiIcon(poi: p, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.title,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (p.name.isNotEmpty && p.kind.isNotEmpty)
                          Text(p.kind, style: TextStyle(color: b.muted)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              if (p.address.isNotEmpty) row(Icons.place_outlined, p.address),
              if (p.hours.isNotEmpty) row(Icons.schedule, p.hours),
              if (p.phone.isNotEmpty) row(Icons.phone_outlined, p.phone),
              if (p.note.isNotEmpty) row(Icons.info_outline, p.note),
              if (shared != null && p.source != Poi.people)
                row(Icons.people_outline, shared.text),
              row(Icons.my_location, coords),
              if (c.id == 'shelter' && onSaveShelter != null) ...[
                const SizedBox(height: 12),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(tr('Додати в мої укриття', 'Add to my shelters')),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onSaveShelter(p);
                  },
                ),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.copy, size: 18),
                  label: Text(tr('Копіювати координати', 'Copy coordinates')),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: coords));
                    Navigator.of(context).pop();
                  },
                ),
              ),
              if (shared != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    icon: const Icon(Icons.lock_outline, size: 18),
                    label: Text(tr('Там зачинено', 'It is locked')),
                    onPressed: () {
                      final messenger = ScaffoldMessenger.of(context);
                      final ok = SharedShelters.instance.vote(
                        shared.lat,
                        shared.lon,
                        ShelterVote.closed,
                      );
                      Navigator.of(context).pop();
                      if (!ok) return showSaveFailed(messenger.context);
                      messenger.showSnackBar(
                        SnackBar(
                          content: Text(
                            tr(
                              'Дякуємо. Якщо так скажуть ще люди, точка '
                                  'зникне з карти.',
                              'Thank you. If others report it too, the mark '
                                  'will be removed from the map.',
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 4),
              Text(
                p.source == Poi.people
                    ? tr(
                        'Точку додали користувачі застосунку. Ні громада, ні '
                            'автори застосунку її не перевіряли, і двері '
                            'можуть бути зачинені.',
                        'This mark was added by app users. Neither the local '
                            'council nor the app authors have checked it, and '
                            'the door may be locked.',
                      )
                    : p.official
                    ? tr(
                        'Офіційні відкриті дані: ${source?.credit ?? 'громада'}. '
                            'Їх оновлюють разом із картою, тож вони можуть '
                            'відставати: коли є зв\'язок, звіряйте з «Дією».',
                        'Official open data: ${source?.credit ?? 'local council'}. '
                            'Updated together with the map, so it may lag '
                            'behind: when online, check against the Diia app.',
                      )
                    : c.id == 'shelter' || c.id == 'resilience'
                    ? tr(
                        'Дані з OpenStreetMap, їх додають волонтери. Список може '
                            'бути неповним або застарілим: коли є зв\'язок, '
                            'звіряйте з картою укриттів у «Дії» чи на сайті громади.',
                        'Data from OpenStreetMap, added by volunteers. The list may '
                            'be incomplete or outdated: when online, check the '
                            'shelter map in the Diia app or on the city website.',
                      )
                    : tr(
                        'Дані з OpenStreetMap, їх додають волонтери. Години й '
                            'телефони могли змінитися.',
                        'Data from OpenStreetMap, added by volunteers. Opening '
                            'hours and phone numbers may have changed.',
                      ),
                style: TextStyle(color: b.muted, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    },
  );
}
