import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/safe_file.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/form_section.dart';
import 'package:uautonomy/widgets/unsaved_guard.dart';

/// Поля медкартки: ключ і підпис. Порядок — як їх питають медики.
List<(String, String, String)> get medFields => [
  ('name', tr('Ім’я', 'Name'), tr('Як до вас звертатися', 'What to call you')),
  (
    'blood',
    tr('Група крові й резус', 'Blood type and Rh'),
    tr('Наприклад, II (A) Rh+', 'For example, A Rh+'),
  ),
  (
    'allergies',
    tr('Алергії', 'Allergies'),
    tr('Ліки, продукти, укуси комах', 'Medicines, foods, insect stings'),
  ),
  (
    'conditions',
    tr('Хронічні хвороби', 'Chronic conditions'),
    tr(
      'Діабет, астма, епілепсія, серце…',
      'Diabetes, asthma, epilepsy, heart…',
    ),
  ),
  (
    'meds',
    tr('Ліки, які приймаєте', 'Medicines you take'),
    tr('Назва і доза', 'Name and dose'),
  ),
  (
    'contact',
    tr('Кому повідомити', 'Who to contact'),
    tr('Ім’я і телефон близької людини', 'Name and phone of someone close'),
  ),
  (
    'notes',
    tr('Інше важливе', 'Other important'),
    tr(
      'Вагітність, кардіостимулятор, імплант…',
      'Pregnancy, pacemaker, implant…',
    ),
  ),
];

/// Поля медкартки по групах: (значок, заголовок, ключі полів).
List<(IconData, String, List<String>)> get medGroups => [
  (Icons.person_outline, tr('Про вас', 'About you'), ['name', 'blood']),
  (
    Icons.medical_information_outlined,
    tr('Здоров’я', 'Health'),
    ['allergies', 'conditions', 'meds', 'notes'],
  ),
  (Icons.call_outlined, tr('Кому повідомити', 'Who to contact'), ['contact']),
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

  /// `false`: запис не вдався, лишається попередня версія.
  static bool save(Map<String, String> v) {
    final f = _file;
    final empty = v.values.every((x) => x.trim().isEmpty);
    if (f != null && !saveRecord(f, empty ? null : jsonEncode(v))) return false;
    data.value = Map.unmodifiable(v);
    return true;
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

  bool _changed() =>
      _editing &&
      _c.entries.any(
        (e) => e.value.text.trim() != (MedCard.data.value[e.key] ?? '').trim(),
      );

  bool _save() {
    final v = {for (final e in _c.entries) e.key: e.value.text.trim()};
    // Не збереглося: форма лишається відкритою, введене не зникає.
    if (!MedCard.save(v)) {
      showSaveFailed(context);
      return false;
    }
    setState(() => _editing = false);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = MedCard.data.value;
    return UnsavedGuard(
      fields: [..._c.values],
      changed: _changed,
      onSave: _save,
      child: Scaffold(
        appBar: pageBar(
          context,
          title: Text(tr('Моя медкартка', 'My medical card')),
          actions: [
            if (!_editing)
              IconButton(
                tooltip: tr('Змінити', 'Edit'),
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => setState(() => _editing = true),
              ),
          ],
        ),
        body: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
            children: [
              if (_editing) ...[
                Text(
                  tr(
                    'Заповніть те, що варто знати медикам, якщо ви не зможете '
                        'сказати самі. Дані лишаються лише на цьому пристрої й нікуди '
                        'не надсилаються. Будь-яке поле можна лишити порожнім.',
                    'Fill in what medics should know if you cannot tell them '
                        'yourself. The data stays on this device only and is not '
                        'sent anywhere. Any field can be left empty.',
                  ),
                  style: t.bodyMedium,
                ),
                const SizedBox(height: 16),
                for (final (icon, title, keys) in medGroups)
                  FormSection(
                    icon: icon,
                    title: title,
                    children: [
                      for (final (k, label, hint) in medFields)
                        if (keys.contains(k))
                          TextField(
                            controller: _c[k],
                            minLines: 1,
                            maxLines: 3,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: formBox(label, hint),
                          ),
                    ],
                  ),
                const SizedBox(height: 4),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: _save,
                  child: Text(tr('Зберегти', 'Save')),
                ),
              ] else ...[
                for (final (icon, title, keys) in medGroups)
                  if (keys.any((k) => (d[k] ?? '').isNotEmpty))
                    FormSection(
                      icon: icon,
                      title: title,
                      children: [
                        for (final (k, label, _) in medFields)
                          if (keys.contains(k) && (d[k] ?? '').isNotEmpty)
                            Column(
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
                      ],
                    ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Зберігається лише на цьому пристрої. Паперову записку з групою '
                        'крові й алергіями все одно варто мати при собі.',
                    'Stored on this device only. Still carry a paper note with '
                        'your blood type and allergies.',
                  ),
                  style: t.bodySmall,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
