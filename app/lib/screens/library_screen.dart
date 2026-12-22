import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/screens/reference_search.dart' show RoutedAnswer;
import 'package:uautonomy/screens/settings_screen.dart';
import 'package:uautonomy/screens/step_reader.dart';
import 'package:uautonomy/src/rust/api/ai.dart' show RouteView, askRoute;
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/src/rust/api/packs.dart' show installedPacks;
import 'package:uautonomy/stats/stats.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/adaptive_nav.dart' show railFrom;
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/cpr_metronome.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';
import 'package:uautonomy/widgets/family_plan.dart';
import 'package:uautonomy/widgets/go_bag.dart';
import 'package:uautonomy/widgets/markdown_view.dart';
import 'package:uautonomy/widgets/saved_lists.dart';
import 'package:uautonomy/widgets/speech.dart';
import 'package:uautonomy/widgets/tourniquet_timer.dart';
import 'package:uautonomy/widgets/video.dart';

/// Головний екран: термінові картки за розділами та офлайн-пошук.
class LibraryScreen extends StatefulWidget {
  const LibraryScreen({
    super.key,
    required this.version,
    this.loadCategories = categories,
    this.searchLibrary = _searchRust,
    this.route = _routeRust,
  });

  final ValueListenable<int> version;

  /// Джерело розділів; у тестах вигляду підставляють приклад.
  final List<CategoryView> Function() loadCategories;

  /// Пошук; у тестах вигляду підставляють свій.
  final List<HitView> Function(String query) searchLibrary;

  /// Чи не криза це: тоді замість результатів показуємо лінію підтримки.
  final RouteView Function(String query) route;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

List<HitView> _searchRust(String q) => search(query: q);
RouteView _routeRust(String q) => askRoute(question: q);

class _LibraryScreenState extends State<LibraryScreen> {
  final _query = TextEditingController();
  List<HitView> _hits = const [];
  RouteView? _crisis;
  List<CategoryView> _categories = const [];

  @override
  void initState() {
    super.initState();
    widget.version.addListener(_reload);
    RecentCards.list.items.addListener(_onRecent);
    _reload();
  }

  void _onRecent() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.version.removeListener(_reload);
    RecentCards.list.items.removeListener(_onRecent);
    _query.dispose();
    _searchFocus.dispose();
    _searchStat?.cancel();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _categories = widget.loadCategories();
      _find(_query.text);
    });
  }

  /// На слова про самогубство пошук за словами дає випадкові картки
  /// («хочу умереть» вело на вибухонебезпечні предмети), тож показуємо
  /// лише лінію підтримки.
  void _find(String q) {
    final empty = q.trim().isEmpty;
    final r = empty ? null : widget.route(q);
    _crisis = r?.topic == 'crisis' ? r : null;
    _hits = empty || _crisis != null ? const [] : widget.searchLibrary(q);
  }

  Timer? _searchStat;

  void _search(String q) {
    setState(() => _find(q));
    // Одна подія на пошук, коли людина перестала друкувати. Лише чи
    // знайшлося щось, без самого тексту.
    _searchStat?.cancel();
    if (q.trim().length >= 3) {
      _searchStat = Timer(const Duration(seconds: 3), () {
        final found = _hits.isNotEmpty || _crisis != null;
        if (mounted) track('search', {'found': found ? 'yes' : 'no'});
      });
    }
  }

  void _open(HitView h) {
    if (h.kind == 'card') {
      final c = card(id: h.key.substring('card:'.length));
      if (c != null) _openCard(c);
    } else {
      _openDoc(h.key);
    }
  }

  /// Від цієї ширини довідки список і картка стоять поруч.
  static const _splitFrom = 960.0;

  bool _split = false;
  double _width = 0;
  final _searchFocus = FocusNode();

  /// Три найчастіші ситуації одразу на головній: на один вибір менше,
  /// ніж через розділ. Картки, якої немає в базі, просто не показуємо.
  static const quickCardIds = [
    'fa-bleeding',
    'cp-air-raid-home',
    'ms-found-object',
  ];

  List<CardView> get _quick => [
    for (final id in quickCardIds)
      ?_categories.expand((c) => c.cards).where((c) => c.id == id).firstOrNull,
  ];
  CategoryView? _category;
  CardView? _card;
  String? _doc;

  void _openCategory(CategoryView c) {
    track('category_open', {'category': c.slug});
    if (_split) {
      setState(() => _category = c);
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => CategoryScreen(category: c)),
      );
    }
  }

  void _openCard(CardView c) {
    if (_split) {
      track('card_open', {'card': c.id, 'category': c.category});
      RecentCards.opened(c.id);
      setState(() {
        _card = c;
        _doc = null;
      });
    } else {
      openCard(context, c);
    }
  }

  void _openDoc(String key) {
    if (_split) {
      setState(() {
        _doc = key;
        _card = null;
      });
    } else {
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => DocScreen(docKey: key)));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Ctrl+F на ПК ставить курсор у пошук.
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _searchFocus.requestFocus,
      },
      child: Focus(child: _layout()),
    );
  }

  Widget _layout() {
    return LayoutBuilder(
      builder: (context, box) {
        _split = box.maxWidth >= _splitFrom;
        _width = box.maxWidth;
        if (!_split) return ContentWidth(child: _list(context));
        final b = BrandColors.of(context);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 380, child: _list(context)),
            VerticalDivider(width: 1, thickness: 1, color: b.line),
            Expanded(child: _detail(context)),
          ],
        );
      },
    );
  }

  Widget _detail(BuildContext context) {
    final c = _card;
    if (c != null) {
      return CardScreen(key: ValueKey(c.id), card: c, standalone: false);
    }
    final d = _doc;
    if (d != null) return DocScreen(key: ValueKey(d), docKey: d);
    return const ReadinessPanel();
  }

  Widget _list(BuildContext context) {
    final searching = _query.text.trim().isNotEmpty;
    final b = BrandColors.of(context);
    final category = _split ? _category : null;
    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(
          child: TabHeader(
            title: tr('Довідка', 'Guide'),
            showMark: !_split,
            trailing: [
              // На ПК налаштування в бічній панелі навігації.
              if (MediaQuery.sizeOf(context).width < railFrom)
                IconButton(
                  icon: const Icon(Icons.settings_outlined),
                  tooltip: tr('Налаштування і відгук', 'Settings and feedback'),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const SettingsScreen(),
                    ),
                  ),
                ),
            ],
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
          sliver: SliverList.list(
            children: [
              SearchBar(
                controller: _query,
                focusNode: _searchFocus,
                hintText: tr(
                  'Пошук: кровотеча, вода, укриття…',
                  'Search: bleeding, water, shelter…',
                ),
                leading: Icon(Icons.search, color: b.muted),
                onChanged: _search,
                trailing: [
                  if (searching)
                    IconButton(
                      icon: const Icon(Icons.clear),
                      tooltip: tr('Очистити', 'Clear'),
                      onPressed: () {
                        _query.clear();
                        _search('');
                      },
                    ),
                ],
              ),
              const SizedBox(height: 12),
              const SosBar(),
              const SizedBox(height: 8),
              const NearestShelterBar(),
              const SizedBox(height: 20),
            ],
          ),
        ),
        if (searching)
          _crisis != null
              ? SliverToBoxAdapter(child: RoutedAnswer(route: _crisis!))
              : _hits.isEmpty
              ? SliverToBoxAdapter(child: _noHits(context))
              : SliverList.list(
                  children: [
                    _SectionLabel(tr('Знайдено', 'Results')),
                    Card(
                      child: Column(
                        children: [
                          for (final (i, h) in _hits.map(hitIn).indexed) ...[
                            if (i > 0) const Divider(indent: 56),
                            ListTile(
                              leading: Icon(switch (h.kind) {
                                'card' => Icons.bolt,
                                'article' => Icons.article_outlined,
                                _ => Icons.local_library_outlined,
                              }),
                              title: Text(h.title),
                              // Джерело окремим рядком: у кінці уривка
                              // воно обрізалось разом з ним.
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (h.snippet.isNotEmpty)
                                    Text(
                                      h.snippet,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  Text(
                                    shortSource(h.source),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: monoLabel(context),
                                  ),
                                ],
                              ),
                              onTap: () => _open(h),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                )
        else if (category != null) ...[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 16, 4),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr('Усі теми', 'All topics'),
                    icon: const Icon(Icons.arrow_back),
                    onPressed: () => setState(() => _category = null),
                  ),
                  Expanded(
                    child: Text(
                      categoryTitle(category.slug, category.title),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: CategoryCardList(
              category: category,
              selectedId: _card?.id,
              chevrons: false,
              onOpen: _openCard,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 24)),
        ] else ...[
          ..._recentSection(),
          if (_quick.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: _SectionLabel(tr('Що робити зараз', 'What to do now')),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              sliver: SliverList.list(
                children: [
                  for (final c in _quick)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _QuickCard(card: c, onTap: () => _openCard(c)),
                    ),
                ],
              ),
            ),
          ],
          SliverToBoxAdapter(
            child: _SectionLabel(
              _quick.isEmpty
                  ? tr('Що робити зараз', 'What to do now')
                  : tr('Усі теми', 'All topics'),
            ),
          ),
          if (_useGrid(context))
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              sliver: SliverGrid.builder(
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 220,
                  mainAxisExtent: 136,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                ),
                itemCount: _categories.length,
                itemBuilder: (context, i) => _CategoryTile(
                  category: _categories[i],
                  onTap: () => _openCategory(_categories[i]),
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
              sliver: SliverToBoxAdapter(
                child: Card(
                  child: Column(
                    children: [
                      for (final (i, c) in _categories.indexed) ...[
                        if (i > 0) const Divider(indent: 64),
                        _CategoryRow(
                          category: c,
                          onTap: () => _openCategory(c),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ],
    );
  }

  /// «Нещодавні»: картки, які щойно читали, крім тих, що й так угорі.
  List<Widget> _recentSection() {
    final all = {for (final c in _categories.expand((c) => c.cards)) c.id: c};
    final quick = quickCardIds.toSet();
    final recent = [
      for (final id in RecentCards.list.items.value)
        if (!quick.contains(id)) ?all[id],
    ];
    if (recent.isEmpty) return const [];
    return [
      SliverToBoxAdapter(child: _SectionLabel(tr('Нещодавні', 'Recent'))),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 12),
        sliver: SliverToBoxAdapter(
          child: Card(
            child: Column(
              children: [
                for (final (i, c) in recent.indexed) ...[
                  if (i > 0) const Divider(indent: 56),
                  ListTile(
                    leading: const Icon(Icons.history),
                    title: Text(cardIn(c).title),
                    onTap: () => _openCard(c),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ];
  }

  /// Плитки — лише на широкому екрані й зі звичайним шрифтом. На
  /// телефоні, у лівій колонці ПК і з великим системним шрифтом — рядки
  /// змінної висоти: у плитці фіксованої висоти назва обрізалась.
  bool _useGrid(BuildContext context) =>
      !_split &&
      _width >= 600 &&
      MediaQuery.textScalerOf(context).scale(1) <= 1.3;

  Widget _noHits(BuildContext context) {
    final t = Theme.of(context).textTheme;
    void ask(String q) {
      _query.text = q;
      _search(q);
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'За запитом «${_query.text.trim()}» нічого не знайдено',
              'Nothing found for "${_query.text.trim()}"',
            ),
            style: t.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            tr(
              'Спробуйте коротше слово або одне з цих:',
              'Try a shorter word or one of these:',
            ),
            style: t.bodyMedium,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q
                  in isEn
                      ? const [
                          'bleeding',
                          'burn',
                          'shelter',
                          'water',
                          'mine',
                          'blackout',
                        ]
                      : const [
                          'кровотеча',
                          'опік',
                          'укриття',
                          'вода',
                          'міна',
                          'блекаут',
                        ])
                ActionChip(label: ChipText(q), onPressed: () => ask(q)),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: () => ask(''),
                icon: const Icon(Icons.grid_view),
                label: Text(tr('Переглянути теми', 'Browse topics')),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Іконка розділу карток за його ідентифікатором.
IconData categoryIcon(String slug) => switch (slug) {
  'first_aid' => Icons.medical_services_outlined,
  'civil_protection' => Icons.shield_outlined,
  'mine_safety' => Icons.warning_amber_rounded,
  'household' => Icons.home_outlined,
  _ => Icons.bolt,
};

String cardsCount(int n) {
  if (isEn) return n == 1 ? '1 card' : '$n cards';
  final m10 = n % 10, m100 = n % 100;
  final word = m10 == 1 && m100 != 11
      ? 'картка'
      : (m10 >= 2 && m10 <= 4 && (m100 < 12 || m100 > 14))
      ? 'картки'
      : 'карток';
  return '$n $word';
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.category, required this.onTap});

  final CategoryView category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    final t = Theme.of(context).textTheme;
    return Material(
      color: b.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: b.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: b.blue,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  categoryIcon(category.slug),
                  color: b.onBlue,
                  size: 22,
                ),
              ),
              const Spacer(),
              Text(
                categoryTitle(category.slug, category.title),
                style: t.titleMedium?.copyWith(fontSize: 16, height: 1.2),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                cardsCount(category.cards.length),
                style: t.bodySmall?.copyWith(color: b.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Пряма кнопка на одну з найчастіших ситуацій.
class _QuickCard extends StatelessWidget {
  const _QuickCard({required this.card, required this.onTap});

  final CardView card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    final t = Theme.of(context).textTheme;
    return Material(
      color: b.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: b.line),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: b.blue,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    categoryIcon(card.category),
                    color: b.onBlue,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    cardIn(card).title,
                    style: t.titleMedium?.copyWith(fontSize: 17, height: 1.25),
                  ),
                ),
                Icon(Icons.chevron_right, color: b.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Розділ рядком: на телефоні й з великим шрифтом.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.onTap});

  final CategoryView category;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = BrandColors.of(context);
    return ListTile(
      minTileHeight: 60,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: b.tint,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Icon(categoryIcon(category.slug), color: b.blue, size: 22),
      ),
      title: Text(categoryTitle(category.slug, category.title)),
      subtitle: Text(cardsCount(category.cards.length)),
      trailing: const RowChevron(),
      onTap: onTap,
    );
  }
}

/// Усі картки одного розділу.
class CategoryScreen extends StatelessWidget {
  const CategoryScreen({super.key, required this.category});

  final CategoryView category;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: pageBar(
        context,
        title: Text(categoryTitle(category.slug, category.title)),
      ),
      body: ContentWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            CategoryCardList(
              category: category,
              onOpen: (c) => openCard(context, c),
            ),
          ],
        ),
      ),
    );
  }
}

/// Картки, з яких у розділі починають: те, що робити негайно. Решта йде
/// за абеткою під другим заголовком. Нової картки, якої тут немає, ніхто
/// не загубить: вона просто стане в абетковий список.
const urgentCardIds = <String, List<String>>{
  'first_aid': [
    'fa-bleeding',
    'fa-cpr-adult',
    'fa-cpr-child',
    'fa-aed',
    'fa-choking',
    'fa-anaphylaxis',
    'fa-recovery-position',
    'fa-chest-wound',
    'fa-amputation',
    'fa-combat',
    'fa-stroke',
    'fa-heart-attack',
    'fa-opioid',
    'fa-drowning',
    'fa-electric',
    'fa-shock',
  ],
  'civil_protection': [
    'cp-air-raid-home',
    'cp-shelling-outdoors',
    'cp-under-rubble',
    'cp-house-fire',
    'cp-chemical',
    'cp-radiation',
  ],
  'mine_safety': [
    'ms-found-object',
    'ms-stepped-on-mine',
    'ms-after-explosion',
  ],
  'household': ['hh-gas-leak', 'hh-elevator', 'hh-mercury'],
};

/// Картки розділу двома групами: спершу термінові в заданому порядку,
/// далі решта за абеткою.
(List<CardView>, List<CardView>) splitUrgent(CategoryView category) {
  final cards = category.cards.map(cardIn).toList();
  final urgent = [
    for (final id in urgentCardIds[category.slug] ?? const <String>[])
      ?cards.where((c) => c.id == id).firstOrNull,
  ];
  final rest = [
    for (final c in cards)
      if (!urgent.contains(c)) c,
  ]..sort((a, b) => compareUk(a.title, b.title));
  return (urgent, rest);
}

/// Список карток розділу. Раніше 32 картки першої допомоги йшли одним
/// списком у випадковому порядку, і «Сильна кровотеча» була п'ятою, а
/// «Опік» — двадцять шостою.
class CategoryCardList extends StatelessWidget {
  const CategoryCardList({
    super.key,
    required this.category,
    required this.onOpen,
    this.selectedId,
    this.chevrons = true,
  });

  final CategoryView category;
  final ValueChanged<CardView> onOpen;
  final String? selectedId;
  final bool chevrons;

  @override
  Widget build(BuildContext context) {
    final (urgent, rest) = splitUrgent(category);
    final aid = category.slug == 'first_aid';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (urgent.isNotEmpty) ...[
          _SectionLabel(
            aid
                ? tr('Загроза життю: дійте одразу', 'Life-threatening: act now')
                : tr('Що робити зараз', 'What to do now'),
          ),
          _group(context, urgent, urgent: true),
          const SizedBox(height: 16),
          if (rest.isNotEmpty)
            _SectionLabel(
              aid
                  ? tr('Інші травми й стани', 'Other injuries and conditions')
                  : tr('Підготуватися заздалегідь', 'Prepare in advance'),
            ),
        ],
        if (rest.isNotEmpty) _group(context, rest, urgent: false),
      ],
    );
  }

  Widget _group(
    BuildContext context,
    List<CardView> cards, {
    required bool urgent,
  }) {
    final b = BrandColors.of(context);
    return Card(
      child: Column(
        children: [
          for (final (i, c) in cards.indexed) ...[
            if (i > 0) Divider(indent: urgent ? 64 : 16),
            ListTile(
              selected: c.id == selectedId,
              leading: urgent
                  ? Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: b.dangerTint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        categoryIcon(category.slug),
                        color: b.danger,
                        size: 22,
                      ),
                    )
                  : null,
              title: Text(c.title),
              subtitle: c.summary == null
                  ? null
                  : Text(
                      c.summary!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              trailing: chevrons ? const RowChevron() : null,
              onTap: () => onOpen(c),
            ),
          ],
        ],
      ),
    );
  }
}

void openCard(BuildContext context, CardView c) {
  track('card_open', {'card': c.id, 'category': c.category});
  RecentCards.opened(c.id);
  Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => CardScreen(card: c)));
}

class CardScreen extends StatefulWidget {
  const CardScreen({super.key, required this.card, this.standalone = true});

  final CardView card;

  /// `false` — картка у правій колонці на ПК, без кнопки «Назад».
  final bool standalone;

  @override
  State<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends State<CardScreen> {
  final _quoteKey = GlobalKey();
  final _quote = ExpansibleController();

  /// «Прочитати оригінал»: розгортає дослівний текст і прокручує до нього.
  Future<void> _showQuote() async {
    _quote.expand();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final ctx = _quoteKey.currentContext;
    if (ctx != null && ctx.mounted) {
      await Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 250),
      );
    }
  }

  @override
  void initState() {
    super.initState();
    Speech.ensure();
  }

  void _steps(CardView card, {bool speak = false}) => Navigator.of(context)
      .push(
        MaterialPageRoute<void>(
          builder: (_) => StepReader(card: card, speak: speak),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final card = cardIn(widget.card);
    final t = Theme.of(context).textTheme;
    final b = BrandColors.of(context);
    final cpr = cprCards[card.id];
    return KeepScreenOn(
      child: Scaffold(
        appBar: widget.standalone
            ? pageBar(context, title: const SizedBox())
            : null,
        body: ContentWidth(
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              widget.standalone ? 0 : 24,
              16,
              32,
            ),
            children: [
              Text(card.title, style: t.headlineSmall),
              const SizedBox(height: 12),
              if (!card.reviewed || card.sourceQuote != null) ...[
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (!card.reviewed)
                      UnreviewedBadge(who: card.reviewRequired),
                    if (card.sourceQuote != null)
                      TextButton.icon(
                        onPressed: _showQuote,
                        icon: const Icon(Icons.description_outlined, size: 18),
                        label: Text(
                          tr('Прочитати оригінал', 'Read the original'),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
              ],
              if (isEn) ...[
                _TranslationNote(translated: shownTranslated(widget.card)),
                const SizedBox(height: 12),
              ],
              if (card.summary != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: b.tint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: DialText(
                    card.summary!,
                    style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              // Крок картки велить записати час джгута: застосунок
              // запам'ятовує його і показує, скільки минуло.
              if (tourniquetCardIds.contains(card.id)) ...[
                const TourniquetTimer(),
                const SizedBox(height: 16),
              ],
              if (cpr != null) ...[
                CprMetronomeButton(perCycle: cpr),
                const SizedBox(height: 16),
              ],
              if (card.id == goBagCardId) ...[
                const GoBagButton(),
                const SizedBox(height: 8),
              ],
              if (familyPlanCards.contains(card.id)) ...[
                const FamilyPlanButton(),
                const SizedBox(height: 16),
              ],
              if (card.steps.length > 1) ...[
                Align(
                  alignment: Alignment.centerLeft,
                  child: ValueListenableBuilder(
                    valueListenable: Speech.available,
                    builder: (context, canSpeak, _) => Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _steps(card),
                          icon: const Icon(Icons.format_size),
                          label: Text(tr('Читати по кроках', 'Step by step')),
                        ),
                        if (canSpeak && !isEn)
                          OutlinedButton.icon(
                            onPressed: () => _steps(card, speak: true),
                            icon: const Icon(Icons.volume_up_outlined),
                            label: const Text('Слухати кроки'),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              CardVideos(cardId: card.id),
              for (final (i, s) in card.steps.indexed)
                MergeSemantics(
                  child: Semantics(
                    label: tr(
                      'Крок ${i + 1} із ${card.steps.length}',
                      'Step ${i + 1} of ${card.steps.length}',
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: b.blue,
                              shape: BoxShape.circle,
                            ),
                            child: ExcludeSemantics(
                              child: Text(
                                '${i + 1}',
                                style: TextStyle(
                                  fontFamily: displayFont,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                  color: b.onBlue,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: DialText(s, style: t.bodyLarge),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              if (card.warnings.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
                  decoration: BoxDecoration(
                    color: b.dangerTint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Чого не робити', 'Do not'),
                        style: t.titleMedium?.copyWith(color: b.danger),
                      ),
                      const SizedBox(height: 6),
                      for (final w in card.warnings)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(Icons.block, size: 20, color: b.danger),
                              const SizedBox(width: 10),
                              Expanded(child: DialText(w, style: t.bodyMedium)),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (card.sourceQuote != null) ...[
                const SizedBox(height: 16),
                _SourceQuote(key: _quoteKey, card: card, controller: _quote),
              ],
              const SizedBox(height: 20),
              Text(
                tr(
                  'Джерело: ${card.source}',
                  'Source (in Ukrainian): ${card.source}',
                ),
                style: t.bodySmall,
              ),
              if (card.sourceUrl != null)
                SelectableText(
                  tr(
                    'Оригінал: ${card.sourceUrl}',
                    'Original: ${card.sourceUrl}',
                  ),
                  style: t.bodySmall,
                ),
              const SizedBox(height: 16),
              const SosBar(),
            ],
          ),
        ),
      ),
    );
  }
}

/// Англійською: картка — переклад з української, правильний оригінал.
/// Якщо перекладу ще немає, пояснюємо, чому текст український.
class _TranslationNote extends StatelessWidget {
  const _TranslationNote({required this.translated});

  final bool translated;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final b = BrandColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.translate, size: 18, color: b.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            translated
                ? 'Translated from Ukrainian. If in doubt, the Ukrainian '
                      'original applies. Emergency numbers in Ukraine: 112 (any '
                      'emergency), 101 (rescue), 102 (police), 103 (ambulance).'
                : 'This card has not been translated yet and is shown in '
                      'Ukrainian. Emergency numbers in Ukraine: 112 (any '
                      'emergency), 101 (rescue), 102 (police), 103 (ambulance).',
            style: t.bodySmall?.copyWith(color: b.muted),
          ),
        ),
      ],
    );
  }
}

/// Дослівний текст офіційного джерела під кроками картки. Кроки вище —
/// переказ простими словами; якщо вони розходяться, правильний цей текст.
class _SourceQuote extends StatelessWidget {
  const _SourceQuote({super.key, required this.card, this.controller});

  final CardView card;
  final ExpansibleController? controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final medical =
        card.category == 'first_aid' || card.reviewRequired == 'medic';
    return Card(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        controller: controller,
        shape: const Border(),
        title: Text(
          medical
              ? tr(
                  'Дослівно з наказу МОЗ № 441',
                  'Verbatim from Ministry of Health Order No. 441 (Ukrainian)',
                )
              : tr(
                  'Дослівно з джерела',
                  'Verbatim from the source (Ukrainian)',
                ),
          style: t.titleMedium,
        ),
        subtitle: Text(
          tr(
            'Офіційний текст. Кроки вище — переказ простими словами; '
                'якщо вони розходяться, правильний цей текст.',
            'The official text in Ukrainian. The steps above retell it in plain '
                'words; if they differ, this text is the correct one.',
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!card.reviewed) ...[
            UnreviewedBadge(who: card.reviewRequired),
            const SizedBox(height: 8),
          ],
          SelectableText(card.sourceQuote!, style: t.bodyMedium),
          if (card.sourceUrl != null) ...[
            const SizedBox(height: 8),
            SelectableText(card.sourceUrl!, style: t.bodySmall),
          ],
        ],
      ),
    );
  }
}

/// Відкриває посилання зі статті: картку чи іншу сторінку довідника.
void openLink(BuildContext context, String target) {
  if (target.startsWith('card:')) {
    final c = card(id: target.substring('card:'.length));
    if (c != null) openCard(context, c);
  } else if (target.startsWith('zim:') || target.startsWith('article:')) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => DocScreen(docKey: target)));
  }
}

/// Стаття з пакета або сторінка довідника ZIM (Markdown).
class DocScreen extends StatelessWidget {
  const DocScreen({super.key, required this.docKey});

  final String docKey;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DocView?>(
      future: document(key: docKey),
      builder: (context, snap) {
        final d = snap.data;
        return Scaffold(
          appBar: pageBar(context, title: Text(d?.title ?? '')),
          body: snap.connectionState != ConnectionState.done
              ? const Center(child: CircularProgressIndicator())
              : d == null
              ? Center(child: Text(tr('Не вдалося відкрити', 'Could not open')))
              : ContentWidth(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    children: [
                      if (!d.reviewed) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: UnreviewedBadge(who: d.reviewRequired),
                        ),
                        const SizedBox(height: 12),
                      ],
                      MarkdownView(
                        data: d.body,
                        onLink: (target) => openLink(context, target),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        tr('Джерело: ${d.source}', 'Source: ${d.source}'),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (d.reviewRequired == 'medic') ...[
                        const SizedBox(height: 8),
                        Text(
                          emergencyNote,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
        );
      },
    );
  }
}

/// Права частина «Довідки» на ПК, поки не відкрито картку. Раніше тут був
/// лише логотип і «Виберіть тему ліворуч», і пів екрана стояло порожнім.
/// Тепер видно, що вже готово до роботи без інтернету, а чого бракує.
class ReadinessPanel extends StatelessWidget {
  const ReadinessPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final b = BrandColors.of(context);
    var kinds = <String>{};
    try {
      kinds = installedPacks().map((p) => p.kind).toSet();
    } catch (_) {
      // Без ядра (тести віджетів) показуємо все як ще не завантажене.
    }
    final items = [
      (
        Icons.bolt_outlined,
        tr('Термінові картки', 'Urgent cards'),
        tr(
          'Кровотеча, тривога, укриття, міни, блекаут.',
          'Bleeding, air raids, shelters, mines, blackouts.',
        ),
        true,
      ),
      (
        Icons.map_outlined,
        tr('Карта вашої області', 'Map of your region'),
        tr(
          'Укриття, лікарні й аптеки поруч без мережі.',
          'Shelters, hospitals and pharmacies nearby, offline.',
        ),
        kinds.contains('map'),
      ),
      (
        Icons.menu_book_outlined,
        tr('Енциклопедії', 'Encyclopedias'),
        tr(
          'Вікіпедія українською і медична довідка.',
          'Ukrainian Wikipedia and a medical reference.',
        ),
        kinds.contains('content'),
      ),
      (
        Icons.forum_outlined,
        tr('ШІ-помічник', 'AI assistant'),
        tr(
          'Відповідає за матеріалами бібліотеки.',
          'Answers from the library, with sources.',
        ),
        kinds.contains('model'),
      ),
    ];
    final missing = items.where((i) => !i.$4).length;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Align(
                alignment: Alignment.centerLeft,
                child: BrandMark(size: 48),
              ),
              const SizedBox(height: 16),
              Text(
                missing == 0
                    ? tr(
                        'Усе готово до роботи без інтернету',
                        'Everything is ready to work offline',
                      )
                    : tr(
                        'Що вже працює без інтернету',
                        'What already works offline',
                      ),
                style: t.titleLarge,
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Виберіть тему ліворуч, і картка відкриється тут.',
                  'Choose a topic on the left and the card opens here.',
                ),
                style: t.bodyMedium?.copyWith(color: b.muted),
              ),
              const SizedBox(height: 20),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: b.surface,
                  border: Border.all(color: b.line),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  children: [
                    for (final (i, item) in items.indexed) ...[
                      if (i > 0) Divider(height: 1, color: b.line),
                      ListTile(
                        leading: Icon(item.$1, color: b.blue),
                        title: Text(item.$2),
                        subtitle: Text(item.$3),
                        trailing: item.$4
                            ? Icon(
                                Icons.check_circle,
                                color: b.blue,
                                semanticLabel: tr('Готово', 'Ready'),
                              )
                            : TextButton(
                                onPressed: () =>
                                    appTabRequest.value = AppTab.packs,
                                child: Text(tr('Додати', 'Add')),
                              ),
                      ),
                    ],
                  ],
                ),
              ),
              if (missing > 0) ...[
                const SizedBox(height: 12),
                Text(
                  tr(
                    'Інтернет потрібен лише раз, щоб завантажити. Або візьміть усе з іншого пристрою у вкладці «Обмін».',
                    'You need internet only once to download. Or get everything from another device in the Share tab.',
                  ),
                  style: t.bodySmall?.copyWith(color: b.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
