import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/nearest.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/form_section.dart';

/// Як додати укриття, поки список порожній.
String get myShelterHowTo => tr(
  'Ще немає. Натисніть на карті значок укриття і виберіть «Додати в мої '
      'укриття» або довго натисніть там, де двері (на ПК — права кнопка '
      'миші). Краще мати два: друге на випадок, якщо перше зачинене.',
  'None yet. Tap a shelter icon on the map and choose “Add to my '
      'shelters”, or long-press where the door is (right click on a PC). '
      'Have two if you can: the second in case the first is locked.',
);

/// Коли людина перевіряла вхід. Застосунок не каже «відчинено»: доступ міг
/// змінитися наступного ж дня.
String shelterCheckedText(ShelterNotes s) => switch (s.checkedAt) {
  final at? => tr(
    'Ви перевіряли ${dateText(at)}. Доступ міг змінитися.',
    'You checked it on ${dateText(at)}. Access may have changed.',
  ),
  null => tr(
    'Ви ще не перевіряли вхід.',
    'You have not checked the entrance yet.',
  ),
};

/// Збережене укриття з відстанню від людини.
typedef NearMyShelter = ({MyPlace place, double meters, String direction});

/// Свої укриття поруч, від найближчого. Далекі (біля роботи чи в іншому
/// місті) під час тривоги не допоможуть.
List<NearMyShelter> nearestMyShelters(
  List<MyPlace> places,
  double lat,
  double lon, {
  double within = sparseShelterMeters,
}) =>
    [
        for (final p in places)
          if (p.isShelter)
            (
              place: p,
              meters: distanceMeters(lat, lon, p.lat, p.lng),
              direction: directionText(lat, lon, p.lat, p.lng),
            ),
      ].where((r) => r.meters <= within).toList()
      ..sort((a, b) => a.meters.compareTo(b.meters));

/// Укриття в списку: як зайти видно одразу, без зайвого натискання.
class ShelterTile extends StatelessWidget {
  const ShelterTile({
    super.key,
    required this.place,
    this.distance,
    required this.onTap,
  });

  final MyPlace place;

  /// «150 м на північ», коли відомо, де людина.
  final String? distance;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = place.shelter ?? const ShelterNotes();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.shield, color: BrandColors.of(context).blue),
      title: Text(
        place.name,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: Text(
        [
          ?distance,
          if (s.entrance.isNotEmpty) s.entrance,
          if (s.fallback.isNotEmpty)
            tr('Якщо зачинено: ${s.fallback}', 'If locked: ${s.fallback}'),
          shelterCheckedText(s),
        ].join('\n'),
      ),
      onTap: onTap,
    );
  }
}

/// Усе записане про укриття і дії з ним.
class ShelterDetails extends StatelessWidget {
  const ShelterDetails({
    super.key,
    required this.place,
    required this.onShow,
    required this.onChecked,
    required this.onEdit,
    required this.onRemove,
  });

  final MyPlace place;
  final VoidCallback onShow;
  final VoidCallback onChecked;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = place.shelter ?? const ShelterNotes();
    Widget part(String title, String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: t.labelLarge),
          const SizedBox(height: 2),
          Text(text, style: t.bodyLarge),
        ],
      ),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(place.name, style: t.titleLarge),
          if (s.entrance.isNotEmpty)
            part(tr('Як зайти', 'How to get in'), s.entrance),
          if (s.fallback.isNotEmpty)
            part(tr('Якщо зачинено', 'If locked'), s.fallback),
          const SizedBox(height: 12),
          Text(shelterCheckedText(s)),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onShow,
            icon: const Icon(Icons.map_outlined),
            label: Text(tr('Показати на карті', 'Show on the map')),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: onChecked,
            icon: const Icon(Icons.check),
            label: Text(tr('Вхід перевірено сьогодні', 'Checked today')),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined),
                label: Text(tr('Змінити', 'Edit')),
              ),
              TextButton.icon(
                onPressed: onRemove,
                icon: const Icon(Icons.delete_outline),
                label: Text(tr('Видалити', 'Delete')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Що зберігає довгий дотик на карті.
enum NewPlaceKind { shelter, other }

Future<NewPlaceKind?> askPlaceKind(BuildContext context) =>
    showModalBottomSheet<NewPlaceKind>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.shield_outlined),
              title: Text(tr('Моє укриття', 'My shelter')),
              subtitle: Text(
                tr(
                  'Як зайти й куди йти, якщо зачинено',
                  'How to get in and where to go if it is locked',
                ),
              ),
              onTap: () => Navigator.of(ctx).pop(NewPlaceKind.shelter),
            ),
            ListTile(
              leading: const Icon(Icons.bookmark_outline),
              title: Text(tr('Інше місце', 'Another place')),
              subtitle: Text(
                tr('Наприклад, місце зустрічі', 'For example, a meeting point'),
              ),
              onTap: () => Navigator.of(ctx).pop(NewPlaceKind.other),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );

/// Записує [place]; `false` — запис не вдався, форма лишається відкритою.
typedef SaveShelter = bool Function(MyPlace place);

/// Форма укриття, нового чи вже збереженого.
class ShelterForm extends StatefulWidget {
  const ShelterForm({super.key, required this.place, required this.onSave});

  final MyPlace place;
  final SaveShelter onSave;

  @override
  State<ShelterForm> createState() => _ShelterFormState();
}

class _ShelterFormState extends State<ShelterForm> {
  late final _old = widget.place.shelter ?? const ShelterNotes();
  late final _name = TextEditingController(text: widget.place.name);
  late final _entrance = TextEditingController(text: _old.entrance);
  late final _fallback = TextEditingController(text: _old.fallback);
  bool _checked = false;
  bool _nameMissing = false;

  @override
  void dispose() {
    _name.dispose();
    _entrance.dispose();
    _fallback.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _nameMissing = true);
    final ok = widget.onSave(
      widget.place.withShelter(
        name,
        ShelterNotes(
          entrance: _entrance.text.trim(),
          fallback: _fallback.text.trim(),
          checkedAt: _checked ? DateTime.now() : _old.checkedAt,
        ),
      ),
    );
    if (ok) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Моє укриття', 'My shelter'))),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: _name,
                maxLength: 60,
                decoration:
                    formBox(
                      tr('Назва', 'Name'),
                      tr(
                        'Наприклад: Школа біля дому',
                        'Example: School near home',
                      ),
                    ).copyWith(
                      errorText: _nameMissing
                          ? tr('Напишіть назву', 'Enter a name')
                          : null,
                    ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _entrance,
                maxLength: 300,
                minLines: 2,
                maxLines: 5,
                decoration: formBox(
                  tr('Як зайти', 'How to get in'),
                  tr(
                    'Наприклад: з двору біля арки, металеві двері, 12 '
                        'сходинок униз',
                    'Example: from the yard by the arch, metal door, 12 '
                        'steps down',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _fallback,
                maxLength: 300,
                minLines: 1,
                maxLines: 4,
                decoration: formBox(
                  tr('Куди йти, якщо зачинено', 'Where to go if it is locked'),
                  tr(
                    'Наприклад: паркінг на Садовій, 3',
                    'Example: car park at 3 Sadova Street',
                  ),
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _checked,
                onChanged: (v) => setState(() => _checked = v ?? false),
                title: Text(
                  tr('Вхід перевірено сьогодні', 'Entrance checked today'),
                ),
                subtitle: Text(shelterCheckedText(_old)),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Перевіряйте вхід, коли немає тривоги. Запис лишається на '
                      'цьому пристрої.',
                  'Check the entrance when there is no alert. The note stays '
                      'on this device.',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _save,
                child: Text(tr('Зберегти', 'Save')),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
