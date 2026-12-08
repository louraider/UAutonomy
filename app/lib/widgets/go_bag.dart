import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/saved_lists.dart';

/// Картка, під якою з'являється чек-лист.
const goBagCardId = 'cp-go-bag';

/// Пункти з картки «Тривожний рюкзак і запаси вдома» (ДСНС), по одному
/// предмету, щоб можна було відмічати зібране.
List<(String, List<(String, String)>)> get goBagGroups => [
  (
    tr('Завжди при собі', 'Always on you'),
    [
      ('passport', tr('Паспорт', 'Passport')),
      (
        'blood-note',
        tr(
          'Записка з групою крові, хронічними хворобами й алергіями',
          'A note with your blood type, chronic illnesses and allergies',
        ),
      ),
    ],
  ),
  (
    tr('У рюкзаку', 'In the bag'),
    [
      ('doc-copies', tr('Копії документів', 'Copies of documents')),
      ('cash', tr('Гроші', 'Cash')),
      ('meds', tr('Ліки, які ви приймаєте', 'Medicines you take')),
      (
        'first-aid',
        tr('Аптечка з турнікетом', 'First aid kit with a tourniquet'),
      ),
      ('water', tr('Вода', 'Water')),
      ('food', tr('Їжа тривалого зберігання', 'Long-life food')),
      (
        'torch',
        tr('Ліхтарик і запасні батарейки', 'Torch and spare batteries'),
      ),
      ('powerbank', tr('Павербанк', 'Power bank')),
      ('clothes', tr('Змінний і теплий одяг', 'Spare and warm clothes')),
      ('hygiene', tr('Засоби гігієни', 'Hygiene items')),
    ],
  ),
  (
    tr('Для дітей', 'For children'),
    [
      ('kid-clothes', tr('Змінний і теплий одяг', 'Spare and warm clothes')),
      ('kid-meds', tr('Ліки', 'Medicines')),
      ('kid-hygiene', tr('Засоби гігієни', 'Hygiene items')),
      ('kid-toy', tr('Улюблена іграшка', 'A favourite toy')),
    ],
  ),
  (
    tr('Для тварин', 'For pets'),
    [
      ('pet-docs', tr('Документи', 'Documents')),
      ('pet-bowl', tr('Миска', 'A bowl')),
      (
        'pet-food',
        tr('Вода і корм на кілька днів', 'Water and food for a few days'),
      ),
    ],
  ),
  (
    tr('Вдома', 'At home'),
    [
      (
        'home-water',
        tr(
          'Запас питної і технічної води',
          'Drinking and household water supply',
        ),
      ),
      ('home-food', tr('Продукти тривалого зберігання', 'Long-life food')),
      ('home-kit', tr('Аптечка', 'First aid kit')),
      ('extinguisher', tr('Вогнегасник', 'Fire extinguisher')),
      ('lights', tr('Ліхтарі, свічки', 'Torches, candles')),
      (
        'stove',
        tr(
          'Чим готувати їжу без газу й електрики',
          'A way to cook without gas or power',
        ),
      ),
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
                ? tr(
                    'Перевірити рюкзак і запаси',
                    'Check your go-bag and supplies',
                  )
                : tr(
                    'Рюкзак і запаси: зібрано $n із $goBagTotal',
                    'Go-bag and supplies: $n of $goBagTotal packed',
                  ),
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
      appBar: pageBar(
        context,
        title: Text(tr('Рюкзак і запаси', 'Go-bag and supplies')),
      ),
      body: ContentWidth(
        child: ValueListenableBuilder(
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
                    tr(
                      'Відмічайте зібране. Відмітки лишаються на цьому пристрої. '
                          'Що з цього потрібно саме вам, вирішуйте за обставинами.',
                      'Tick what you have packed. Ticks stay on this device. '
                          'Decide what you need based on your situation.',
                    ),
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
                        child: Text(
                          tr('Зняти всі відмітки', 'Clear all ticks'),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
