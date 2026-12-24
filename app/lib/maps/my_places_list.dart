import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';
import 'package:uautonomy/maps/my_shelters.dart';

/// Як зберегти місце: на телефоні довгий дотик, на ПК права кнопка миші.
String get myPlacesHowTo => tr(
  'Довгий дотик на карті (на ПК — права кнопка миші) зберігає укриття '
      'або інше місце, наприклад «Місце зустрічі».',
  'A long press on the map (right click on a PC) saves a shelter or '
      'another place, for example “Meeting point”.',
);

/// Попередження: позначка — нотатка людини, а не перевірене укриття.
String get myPlacesNote => tr(
  'Позначки лише на цьому пристрої й не потрапляють в обмін. Це ваші '
      'нотатки: застосунок не перевіряє, чи там безпечно й відчинено.',
  'These marks stay on this device and are not shared. They are your '
      'notes: the app does not check whether the place is safe or open.',
);

/// Список «Моїх місць» для нижньої панелі на карті.
class MyPlacesList extends StatelessWidget {
  const MyPlacesList({
    super.key,
    required this.places,
    required this.regionTitle,
    required this.onGo,
    required this.onRemove,
    this.onOpen,
  });

  final List<MyPlace> places;
  final String Function(String regionId) regionTitle;
  final void Function(MyPlace p) onGo;
  final void Function(MyPlace p) onRemove;

  /// Відкрити записане про укриття.
  final void Function(MyPlace p)? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final shelters = [
      for (final p in places)
        if (p.isShelter) p,
    ];
    final others = [
      for (final p in places)
        if (!p.isShelter) p,
    ];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text(tr('Мої укриття', 'My shelters'), style: t.titleLarge),
        if (shelters.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(myShelterHowTo),
          ),
        for (final p in shelters)
          ShelterTile(place: p, onTap: () => onOpen?.call(p)),
        const SizedBox(height: 16),
        Text(tr('Інші місця', 'Other places'), style: t.titleLarge),
        const SizedBox(height: 4),
        if (others.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              tr('Ще немає. $myPlacesHowTo', 'None yet. $myPlacesHowTo'),
            ),
          ),
        for (final p in others)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.bookmark),
            title: Text(p.name),
            subtitle: Text(
              tr(
                '${regionTitle(p.region)} · збережено ${p.savedText}',
                '${regionTitle(p.region)} · saved ${p.savedText}',
              ),
            ),
            onTap: () => onGo(p),
            trailing: IconButton(
              tooltip: tr('Видалити «${p.name}»', 'Delete “${p.name}”'),
              icon: const Icon(Icons.delete_outline),
              onPressed: () => onRemove(p),
            ),
          ),
        const SizedBox(height: 8),
        Text(myPlacesNote, style: t.bodySmall),
      ],
    );
  }
}

/// Видалене не повернути, тож спершу перепитуємо.
Future<bool> confirmRemovePlace(BuildContext context, MyPlace p) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Видалити «${p.name}»?', 'Delete “${p.name}”?')),
        content: SingleChildScrollView(
          child: Text(
            p.isShelter
                ? tr(
                    'Разом з укриттям зникне все, що ви про нього записали. '
                        'Повернути запис не вийде.',
                    'Everything you wrote about this shelter will be deleted '
                        'too. This cannot be undone.',
                  )
                : tr('Повернути позначку не вийде.', 'This cannot be undone.'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Скасувати', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Видалити', 'Delete')),
          ),
        ],
      ),
    ) ??
    false;

/// Діалог назви для нового місця. `null` — людина передумала.
Future<String?> askPlaceName(BuildContext context) {
  final c = TextEditingController(text: tr('Місце зустрічі', 'Meeting point'));
  c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('Зберегти місце', 'Save place')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: c,
            autofocus: true,
            maxLength: 60,
            decoration: InputDecoration(labelText: tr('Назва', 'Name')),
            onSubmitted: (v) => Navigator.of(ctx).pop(v.trim()),
          ),
          Text(myPlacesNote, style: Theme.of(ctx).textTheme.bodySmall),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(tr('Скасувати', 'Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(c.text.trim()),
          child: Text(tr('Зберегти', 'Save')),
        ),
      ],
    ),
  );
}
