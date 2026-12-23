import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/safe_file.dart';
import 'package:uautonomy/theme.dart';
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

/// Значки груп у тому ж порядку, що й [goBagGroups].
const _groupIcons = [
  Icons.badge_outlined,
  Icons.backpack_outlined,
  Icons.child_care_outlined,
  Icons.pets_outlined,
  Icons.home_outlined,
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
            void save(List<String> v) {
              if (!goBagChecks.set(v)) showSaveFailed(context);
            }

            void toggle(String id, bool on) =>
                save(on ? [...done, id] : done.where((x) => x != id).toList());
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
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: _Progress(done: set.length, total: goBagTotal),
                ),
                for (final (gi, (title, items)) in goBagGroups.indexed)
                  _Group(
                    icon: _groupIcons[gi % _groupIcons.length],
                    title: title,
                    done: items.where((i) => set.contains(i.$1)).length,
                    children: [
                      for (final (id, label) in items)
                        CheckboxListTile(
                          value: set.contains(id),
                          onChanged: (v) => toggle(id, v ?? false),
                          title: Text(label),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                    ],
                  ),
                if (done.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        onPressed: () => save(const []),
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

/// Скільки вже зібрано з усього списку.
class _Progress extends StatelessWidget {
  const _Progress({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Зібрано $done із $total', '$done of $total packed'),
          style: t.labelLarge,
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: total == 0 ? 0 : done / total,
            minHeight: 8,
            color: b.blue,
            backgroundColor: b.tint,
          ),
        ),
      ],
    );
  }
}

/// Група речей у картці: значок, назва і скільки з неї вже зібрано.
class _Group extends StatelessWidget {
  const _Group({
    required this.icon,
    required this.title,
    required this.done,
    required this.children,
  });

  final IconData icon;
  final String title;
  final int done;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    final t = Theme.of(context).textTheme;
    final all = done == children.length;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: b.tint,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    all ? Icons.check : icon,
                    color: b.blue,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(child: Text(title, style: t.titleMedium)),
                Text(
                  tr(
                    '$done із ${children.length}',
                    '$done of ${children.length}',
                  ),
                  style: t.labelLarge,
                ),
              ],
            ),
          ),
          ...children,
          const SizedBox(height: 6),
        ],
      ),
    );
  }
}
