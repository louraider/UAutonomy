import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Контакт близької людини.
typedef FamilyContact = ({String name, String phone});

/// Сімейний план: кому дзвонити і де зустрітися, якщо зв'язку немає.
class FamilyPlanData {
  const FamilyPlanData({
    this.contacts = const [],
    this.meetNear = '',
    this.meetFar = '',
    this.notes = '',
  });

  final List<FamilyContact> contacts;

  /// Місце зустрічі поруч з домом (якщо додому не можна).
  final String meetNear;

  /// Місце зустрічі за межами району чи міста (якщо евакуація).
  final String meetFar;

  /// Хто забирає дітей, де ключі, документи тощо.
  final String notes;

  bool get isEmpty =>
      contacts.isEmpty &&
      meetNear.trim().isEmpty &&
      meetFar.trim().isEmpty &&
      notes.trim().isEmpty;

  Map<String, Object> toJson() => {
    'contacts': [
      for (final c in contacts) {'name': c.name, 'phone': c.phone},
    ],
    'meet_near': meetNear,
    'meet_far': meetFar,
    'notes': notes,
  };

  static FamilyPlanData fromJson(Map<String, dynamic> m) => FamilyPlanData(
    contacts: [
      for (final c in (m['contacts'] as List? ?? const []))
        if (c is Map)
          (name: '${c['name'] ?? ''}', phone: '${c['phone'] ?? ''}'),
    ],
    meetNear: '${m['meet_near'] ?? ''}',
    meetFar: '${m['meet_far'] ?? ''}',
    notes: '${m['notes'] ?? ''}',
  );
}

/// Зберігається лише в теці застосунку на пристрої.
class FamilyPlan {
  FamilyPlan._();

  static final data = ValueNotifier<FamilyPlanData>(const FamilyPlanData());
  static File? _file;

  static Future<void> init(String dataDir) async {
    _file = File('$dataDir/family_plan.json');
    try {
      final f = _file!;
      if (await f.exists()) {
        data.value = FamilyPlanData.fromJson(
          jsonDecode(await f.readAsString()) as Map<String, dynamic>,
        );
      }
    } catch (_) {}
  }

  static void save(FamilyPlanData v) {
    data.value = v;
    try {
      final f = _file;
      if (f == null) return;
      if (v.isEmpty) {
        if (f.existsSync()) f.deleteSync();
      } else {
        f.writeAsStringSync(jsonEncode(v.toJson()));
      }
    } catch (_) {}
  }
}

/// Картки, на яких є кнопка сімейного плану.
const familyPlanCards = {'cp-go-bag', 'cp-evacuation'};

void openFamilyPlan(BuildContext context) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => const FamilyPlanScreen()));

/// Кнопка на картках про евакуацію й тривожний рюкзак.
class FamilyPlanButton extends StatelessWidget {
  const FamilyPlanButton({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: FamilyPlan.data,
    builder: (context, d, _) => OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        alignment: Alignment.centerLeft,
      ),
      onPressed: () => openFamilyPlan(context),
      icon: const Icon(Icons.family_restroom),
      label: Text(
        d.isEmpty
            ? 'Сімейний план: кому дзвонити й де зустрітися'
            : 'Сімейний план: відкрити',
      ),
    ),
  );
}

class FamilyPlanScreen extends StatefulWidget {
  const FamilyPlanScreen({super.key});

  @override
  State<FamilyPlanScreen> createState() => _FamilyPlanScreenState();
}

class _FamilyPlanScreenState extends State<FamilyPlanScreen> {
  late bool _editing = FamilyPlan.data.value.isEmpty;
  final _names = <TextEditingController>[];
  final _phones = <TextEditingController>[];
  final _near = TextEditingController();
  final _far = TextEditingController();
  final _notes = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final d = FamilyPlan.data.value;
    for (final c in [..._names, ..._phones]) {
      c.dispose();
    }
    _names.clear();
    _phones.clear();
    for (final c in d.contacts) {
      _addRow(c.name, c.phone);
    }
    if (_names.isEmpty) _addRow();
    _near.text = d.meetNear;
    _far.text = d.meetFar;
    _notes.text = d.notes;
  }

  void _addRow([String name = '', String phone = '']) {
    _names.add(TextEditingController(text: name));
    _phones.add(TextEditingController(text: phone));
  }

  @override
  void dispose() {
    for (final c in [..._names, ..._phones, _near, _far, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  void _save() {
    FamilyPlan.save(
      FamilyPlanData(
        contacts: [
          for (var i = 0; i < _names.length; i++)
            if (_names[i].text.trim().isNotEmpty ||
                _phones[i].text.trim().isNotEmpty)
              (name: _names[i].text.trim(), phone: _phones[i].text.trim()),
        ],
        meetNear: _near.text.trim(),
        meetFar: _far.text.trim(),
        notes: _notes.text.trim(),
      ),
    );
    setState(() {
      _editing = false;
      _load();
    });
  }

  InputDecoration _box(String label, [String? hint]) => InputDecoration(
    labelText: label,
    hintText: hint,
    border: const OutlineInputBorder(),
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = FamilyPlan.data.value;
    final phone = Platform.isAndroid || Platform.isIOS;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Сімейний план'),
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
        children: _editing
            ? [
                Text(
                  'Домовтеся заздалегідь, кому дзвонити і де зустрітися, '
                  'якщо зв’язку немає або додому не можна. Дані лишаються '
                  'лише на цьому пристрої.',
                  style: t.bodyMedium,
                ),
                const SizedBox(height: 16),
                Text('Контакти', style: t.titleMedium),
                const SizedBox(height: 8),
                for (var i = 0; i < _names.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _names[i],
                            textCapitalization: TextCapitalization.words,
                            decoration: _box('Ім’я', 'Мама'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _phones[i],
                            keyboardType: TextInputType.phone,
                            decoration: _box('Телефон', '+380…'),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Прибрати контакт',
                          icon: const Icon(Icons.close),
                          onPressed: _names.length < 2
                              ? null
                              : () => setState(() {
                                  _names.removeAt(i).dispose();
                                  _phones.removeAt(i).dispose();
                                }),
                        ),
                      ],
                    ),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(_addRow),
                    icon: const Icon(Icons.person_add_alt),
                    label: const Text('Додати контакт'),
                  ),
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _near,
                  maxLines: 2,
                  minLines: 1,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _box(
                    'Де зустрічаємось поруч з домом',
                    'Біля школи № 5, головний вхід',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _far,
                  maxLines: 2,
                  minLines: 1,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _box(
                    'Де зустрічаємось, якщо треба їхати',
                    'У тітки у Вінниці, вул. Соборна, 10',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _notes,
                  maxLines: 4,
                  minLines: 2,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: _box(
                    'Ще домовленості',
                    'Хто забирає дітей, де ключі й документи',
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(onPressed: _save, child: const Text('Зберегти')),
              ]
            : [
                if (d.contacts.isNotEmpty) ...[
                  Text('Кому дзвонити', style: t.titleMedium),
                  for (final c in d.contacts)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        c.name.isEmpty ? c.phone : c.name,
                        style: t.titleLarge,
                      ),
                      subtitle: c.name.isEmpty
                          ? null
                          : SelectableText(c.phone, style: t.titleMedium),
                      trailing: phone && c.phone.isNotEmpty
                          ? IconButton.filledTonal(
                              tooltip: 'Подзвонити: ${c.name}',
                              icon: const Icon(Icons.call),
                              onPressed: () =>
                                  launchUrl(Uri(scheme: 'tel', path: c.phone)),
                            )
                          : null,
                    ),
                  const SizedBox(height: 12),
                ],
                for (final (label, v) in [
                  ('Зустрічаємось поруч з домом', d.meetNear),
                  ('Зустрічаємось, якщо треба їхати', d.meetFar),
                  ('Домовленості', d.notes),
                ])
                  if (v.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(label, style: t.labelLarge),
                          SelectableText(
                            v,
                            style: t.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                const SizedBox(height: 8),
                Text(
                  'Зберігається лише на цьому пристрої. Запишіть номери й '
                  'місця зустрічі ще й на папері: телефон може сісти.',
                  style: t.bodySmall,
                ),
              ],
      ),
    );
  }
}
