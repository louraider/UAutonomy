import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/my_places.dart';

/// Як зберегти місце: на телефоні довгий дотик, на ПК права кнопка миші.
String get myPlacesHowTo => tr(
  'Довгий дотик на карті (на ПК — права кнопка миші) зберігає точку з '
      'вашою назвою, наприклад «Місце зустрічі».',
  'A long press on the map (right click on a PC) saves a point with '
      'your own name, for example “Meeting point”.',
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
  });

  final List<MyPlace> places;
  final String Function(String regionId) regionTitle;
  final void Function(MyPlace p) onGo;
  final void Function(MyPlace p) onRemove;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        Text(tr('Мої місця', 'My places'), style: t.titleLarge),
        const SizedBox(height: 4),
        Text(myPlacesNote, style: t.bodySmall),
        const SizedBox(height: 8),
        if (places.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              tr('Ще немає. $myPlacesHowTo', 'None yet. $myPlacesHowTo'),
            ),
          ),
        for (final p in places)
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
      ],
    );
  }
}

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
