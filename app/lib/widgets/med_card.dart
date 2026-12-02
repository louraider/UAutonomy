import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Поля медкартки: ключ і підпис. Порядок — як їх питають медики.
const medFields = <(String, String, String)>[
  ('name', 'Ім’я', 'Як до вас звертатися'),
  ('blood', 'Група крові й резус', 'Наприклад, II (A) Rh+'),
  ('allergies', 'Алергії', 'Ліки, продукти, укуси комах'),
  ('conditions', 'Хронічні хвороби', 'Діабет, астма, епілепсія, серце…'),
  ('meds', 'Ліки, які приймаєте', 'Назва і доза'),
  ('contact', 'Кому повідомити', 'Ім’я і телефон близької людини'),
  ('notes', 'Інше важливе', 'Вагітність, кардіостимулятор, імплант…'),
];

/// Медкартка на випадок біди: лише в теці застосунку на пристрої.
class MedCard {
  MedCard._();

  static final data = ValueNotifier<Map<String, String>>(const {});
  static File? _file;

  static Future<void> init(String dataDir) async {
    _file = File('$dataDir/med_card.json');
    try {
      final f = _file!;
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        data.value = {for (final e in m.entries) e.key: '${e.value}'};
      }
    } catch (_) {}
  }

  static bool get isEmpty => data.value.values.every((v) => v.trim().isEmpty);

  static void save(Map<String, String> v) {
    data.value = Map.unmodifiable(v);
    try {
      final f = _file;
      if (f == null) return;
      if (isEmpty) {
        if (f.existsSync()) f.deleteSync();
      } else {
        f.writeAsStringSync(jsonEncode(v));
      }
    } catch (_) {}
  }
}

void openMedCard(BuildContext context) =>
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const MedCardScreen()));

/// Перегляд великими літерами (показати медику) і редагування.
class MedCardScreen extends StatefulWidget {
  const MedCardScreen({super.key});

  @override
  State<MedCardScreen> createState() => _MedCardScreenState();
}

class _MedCardScreenState extends State<MedCardScreen> {
  late bool _editing = MedCard.isEmpty;
  late final _c = {
    for (final (k, _, _) in medFields)
      k: TextEditingController(text: MedCard.data.value[k] ?? ''),
  };

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    MedCard.save({for (final e in _c.entries) e.key: e.value.text.trim()});
    setState(() => _editing = false);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = MedCard.data.value;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Моя медкартка'),
        actions: [
          if (!_editing)
            IconButton(
              tooltip: 'Змінити',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => setState(() => _editing = true),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          if (_editing) ...[
            Text(
              'Заповніть те, що варто знати медикам, якщо ви не зможете '
              'сказати самі. Дані лишаються лише на цьому пристрої й нікуди '
              'не надсилаються. Будь-яке поле можна лишити порожнім.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: 12),
            for (final (k, label, hint) in medFields)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextField(
                  controller: _c[k],
                  minLines: 1,
                  maxLines: 3,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: label,
                    hintText: hint,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
            FilledButton(onPressed: _save, child: const Text('Зберегти')),
          ] else ...[
            for (final (k, label, _) in medFields)
              if ((d[k] ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: t.labelLarge),
                      SelectableText(
                        d[k]!,
                        style: t.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: 8),
            Text(
              'Зберігається лише на цьому пристрої. Паперову записку з групою '
              'крові й алергіями все одно варто мати при собі.',
              style: t.bodySmall,
            ),
          ],
        ],
      ),
    );
  }
}
