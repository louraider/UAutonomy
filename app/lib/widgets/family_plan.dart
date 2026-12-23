import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/safe_file.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/form_section.dart';
import 'package:uautonomy/widgets/unsaved_guard.dart';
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

  /// `false`: запис не вдався, лишається попередня версія.
  static bool save(FamilyPlanData v) {
    final f = _file;
    if (f != null &&
        !saveRecord(f, v.isEmpty ? null : jsonEncode(v.toJson()))) {
      return false;
    }
    data.value = v;
    return true;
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
            ? tr(
                'Сімейний план: кому дзвонити й де зустрітися',
                'Family plan: who to call and where to meet',
              )
            : tr('Сімейний план: відкрити', 'Family plan: open'),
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

  FamilyPlanData get _typed => FamilyPlanData(
    contacts: [
      for (var i = 0; i < _names.length; i++)
        if (_names[i].text.trim().isNotEmpty ||
            _phones[i].text.trim().isNotEmpty)
          (name: _names[i].text.trim(), phone: _phones[i].text.trim()),
    ],
    meetNear: _near.text.trim(),
    meetFar: _far.text.trim(),
    notes: _notes.text.trim(),
  );

  bool _changed() =>
      _editing &&
      jsonEncode(_typed.toJson()) != jsonEncode(FamilyPlan.data.value.toJson());

  bool _save() {
    // Не збереглося: форма лишається відкритою, введене не зникає.
    if (!FamilyPlan.save(_typed)) {
      showSaveFailed(context);
      return false;
    }
    setState(() {
      _editing = false;
      _load();
    });
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final d = FamilyPlan.data.value;
    final phone = Platform.isAndroid || Platform.isIOS;
    return UnsavedGuard(
      fields: [..._names, ..._phones, _near, _far, _notes],
      changed: _changed,
      onSave: _save,
      child: Scaffold(
        appBar: pageBar(
          context,
          title: Text(tr('Сімейний план', 'Family plan')),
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
            children: _editing
                ? [
                    Text(
                      tr(
                        'Домовтеся заздалегідь, кому дзвонити і де зустрітися, '
                            'якщо зв’язку немає або додому не можна. Дані лишаються '
                            'лише на цьому пристрої.',
                        'Agree in advance who to call and where to meet if there '
                            'is no signal or you cannot go home. The data stays on '
                            'this device only.',
                      ),
                      style: t.bodyMedium,
                    ),
                    const SizedBox(height: 16),
                    FormSection(
                      icon: Icons.call_outlined,
                      title: tr('Кому дзвонити', 'Who to call'),
                      note: tr(
                        'Додайте когось і за межами міста: туди інколи легше додзвонитися.',
                        'Add someone outside your city too: calls there sometimes get through more easily.',
                      ),
                      children: [
                        for (var i = 0; i < _names.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _names[i],
                                    textCapitalization:
                                        TextCapitalization.words,
                                    decoration: formBox(
                                      tr('Ім’я', 'Name'),
                                      tr('Мама', 'Mum'),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: TextField(
                                    controller: _phones[i],
                                    keyboardType: TextInputType.phone,
                                    decoration: formBox(
                                      tr('Телефон', 'Phone'),
                                      '+380…',
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: tr(
                                    'Прибрати контакт',
                                    'Remove contact',
                                  ),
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
                            label: Text(tr('Додати контакт', 'Add contact')),
                          ),
                        ),
                      ],
                    ),
                    FormSection(
                      icon: Icons.place_outlined,
                      title: tr('Де зустрічаємось', 'Where we meet'),
                      children: [
                        TextField(
                          controller: _near,
                          maxLines: 2,
                          minLines: 1,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: formBox(
                            tr('Поруч з домом', 'Near home'),
                            tr(
                              'Біля школи № 5, головний вхід',
                              'School No. 5, main entrance',
                            ),
                          ),
                        ),
                        TextField(
                          controller: _far,
                          maxLines: 2,
                          minLines: 1,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: formBox(
                            tr('Якщо треба їхати', 'If we have to leave'),
                            tr(
                              'У тітки у Вінниці, вул. Соборна, 10',
                              'At our aunt’s in Vinnytsia, 10 Soborna St',
                            ),
                          ),
                        ),
                      ],
                    ),
                    FormSection(
                      icon: Icons.handshake_outlined,
                      title: tr('Інші домовленості', 'Other arrangements'),
                      children: [
                        TextField(
                          controller: _notes,
                          maxLines: 4,
                          minLines: 2,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: formBox(
                            tr('Ще домовленості', 'Other arrangements'),
                            tr(
                              'Хто забирає дітей, де ключі й документи',
                              'Who picks up the children, where the keys and documents are',
                            ),
                          ),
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
                  ]
                : [
                    if (d.contacts.isNotEmpty) ...[
                      Text(
                        tr('Кому дзвонити', 'Who to call'),
                        style: t.titleMedium,
                      ),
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
                                  tooltip: tr(
                                    'Подзвонити: ${c.name}',
                                    'Call ${c.name}',
                                  ),
                                  icon: const Icon(Icons.call),
                                  onPressed: () => launchUrl(
                                    Uri(scheme: 'tel', path: c.phone),
                                  ),
                                )
                              : null,
                        ),
                      const SizedBox(height: 12),
                    ],
                    for (final (label, v) in [
                      (
                        tr(
                          'Зустрічаємось поруч з домом',
                          'Meeting place near home',
                        ),
                        d.meetNear,
                      ),
                      (
                        tr(
                          'Зустрічаємось, якщо треба їхати',
                          'Meeting place if we have to leave',
                        ),
                        d.meetFar,
                      ),
                      (tr('Домовленості', 'Arrangements'), d.notes),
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
                      tr(
                        'Зберігається лише на цьому пристрої. Запишіть номери й '
                            'місця зустрічі ще й на папері: телефон може сісти.',
                        'Stored on this device only. Also write the numbers and '
                            'meeting places on paper: a phone can run flat.',
                      ),
                      style: t.bodySmall,
                    ),
                  ],
          ),
        ),
      ),
    );
  }
}
