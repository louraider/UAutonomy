import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/widgets/saved_lists.dart';

/// Картка, під якою з'являється чек-лист.
const goBagCardId = 'cp-go-bag';

/// Пункти з картки «Тривожний рюкзак і запаси вдома» (ДСНС), по одному
/// предмету, щоб можна було відмічати зібране.
const goBagGroups = <(String, List<(String, String)>)>[
  (
    'Завжди при собі',
    [
      ('passport', 'Паспорт'),
      (
        'blood-note',
        'Записка з групою крові, хронічними хворобами й алергіями',
      ),
    ],
  ),
  (
    'У рюкзаку',
    [
      ('doc-copies', 'Копії документів'),
      ('cash', 'Гроші'),
      ('meds', 'Ліки, які ви приймаєте'),
      ('first-aid', 'Аптечка з турнікетом'),
      ('water', 'Вода'),
      ('food', 'Їжа тривалого зберігання'),
      ('torch', 'Ліхтарик і запасні батарейки'),
      ('powerbank', 'Павербанк'),
      ('clothes', 'Змінний і теплий одяг'),
      ('hygiene', 'Засоби гігієни'),
    ],
  ),
  (
    'Для дітей',
    [
      ('kid-clothes', 'Змінний і теплий одяг'),
      ('kid-meds', 'Ліки'),
      ('kid-hygiene', 'Засоби гігієни'),
      ('kid-toy', 'Улюблена іграшка'),
    ],
  ),
  (
    'Для тварин',
    [
      ('pet-docs', 'Документи'),
      ('pet-bowl', 'Миска'),
      ('pet-food', 'Вода і корм на кілька днів'),
    ],
  ),
  (
    'Вдома',
    [
      ('home-water', 'Запас питної і технічної води'),
      ('home-food', 'Продукти тривалого зберігання'),
      ('home-kit', 'Аптечка'),
      ('extinguisher', 'Вогнегасник'),
      ('lights', 'Ліхтарі, свічки'),
      ('stove', 'Чим готувати їжу без газу й електрики'),
    ],
  ),
];

int get goBagTotal => goBagGroups.fold(0, (n, g) => n + g.$2.length);

/// Кнопка в картці: «Перевірити рюкзак: 5 із 25».
class GoBagButton extends StatelessWidget {
  const GoBagButton({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: goBagChecks.items,
    builder: (context, done, _) {
      final n = done.length;
      return Align(
        alignment: Alignment.centerLeft,
        child: FilledButton.tonalIcon(
          onPressed: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: (_) => const GoBagScreen())),
          icon: const Icon(Icons.checklist),
          label: Text(
            n == 0
                ? 'Перевірити рюкзак і запаси'
                : 'Рюкзак і запаси: зібрано $n із $goBagTotal',
          ),
        ),
      );
    },
  );
}

class GoBagScreen extends StatelessWidget {
  const GoBagScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Рюкзак і запаси')),
      body: ValueListenableBuilder(
        valueListenable: goBagChecks.items,
        builder: (context, done, _) {
          final set = done.toSet();
          void toggle(String id, bool on) => goBagChecks.set(
            on ? [...done, id] : done.where((x) => x != id).toList(),
          );
          return ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  'Відмічайте зібране. Відмітки лишаються на цьому пристрої. '
                  'Що з цього потрібно саме вам, вирішуйте за обставинами.',
                  style: t.bodyMedium,
                ),
              ),
              for (final (title, items) in goBagGroups) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(title, style: t.titleMedium),
                ),
                for (final (id, label) in items)
                  CheckboxListTile(
                    value: set.contains(id),
                    onChanged: (v) => toggle(id, v ?? false),
                    title: Text(label),
                    controlAffinity: ListTileControlAffinity.leading,
                  ),
              ],
              if (done.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => goBagChecks.set(const []),
                      child: const Text('Зняти всі відмітки'),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
