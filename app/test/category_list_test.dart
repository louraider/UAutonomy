import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/screens/common.dart' show compareUk;
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/theme.dart';

/// Картки з `content/cards`, як їх бачить застосунок: (розділ, id, назва).
List<(String, String, String)> _content() => [
  for (final f in Directory('../content/cards').listSync().whereType<File>())
    if (f.path.endsWith('.json'))
      for (final c in jsonDecode(f.readAsStringSync()) as List)
        (c['category'] as String, c['id'] as String, c['title'] as String),
];

CategoryView _category(String slug) => CategoryView(
  slug: slug,
  title: slug,
  cards: [
    for (final (cat, id, title) in _content())
      if (cat == slug)
        CardView(
          id: id,
          category: cat,
          title: title,
          steps: const [],
          warnings: const [],
          source: '',
          reviewed: false,
        ),
  ],
);

void main() {
  test('Термінові й швидкі картки є в базі й у своєму розділі', () {
    final known = {for (final (cat, id, _) in _content()) id: cat};
    for (final MapEntry(key: slug, value: ids) in urgentCardIds.entries) {
      for (final id in ids) {
        expect(known[id], slug, reason: '$id має бути в розділі $slug');
      }
      expect(ids.toSet().length, ids.length, reason: 'повтор у $slug');
    }
  });

  test('Перша допомога: спершу кровотеча й реанімація, решта за абеткою', () {
    final (urgent, rest) = splitUrgent(_category('first_aid'));
    expect(urgent.first.id, 'fa-bleeding');
    expect(urgent[1].id, 'fa-cpr-adult');
    expect(rest.map((c) => c.id), isNot(contains('fa-bleeding')));
    expect(urgent.length + rest.length, _category('first_aid').cards.length);
    final titles = rest.map((c) => c.title).toList();
    expect(titles, [...titles]..sort(compareUk));
  });

  testWidgets('Розділ показує дві групи з заголовками', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(Brightness.light),
        home: Scaffold(
          body: SingleChildScrollView(
            child: CategoryCardList(
              category: _category('civil_protection'),
              onOpen: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Що робити зараз'), findsOneWidget);
    expect(find.text('Підготуватися заздалегідь'), findsOneWidget);
    final air = tester.getTopLeft(find.text('Повітряна тривога, а ви вдома'));
    final bag = tester.getTopLeft(find.text('Тривожний рюкзак і запаси вдома'));
    expect(air.dy, lessThan(bag.dy));
  });
}
