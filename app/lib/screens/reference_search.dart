import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/src/rust/api/ai.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/screens/common.dart';

RouteView _routeRust(String q) => askRoute(question: q);
List<HitView> _searchRust(String q) => search(query: q);

/// «Знайти в довідці» в «Помічнику» без моделі: термінові запити (кровотеча,
/// міна, тривога) ведуть прямо до карток, решта шукається в бібліотеці.
/// Усе локально, тож вкладка корисна й без кількох вільних гігабайтів.
class ReferenceSearch extends StatefulWidget {
  const ReferenceSearch({
    super.key,
    this.route = _routeRust,
    this.searchLibrary = _searchRust,
  });

  final RouteView Function(String question) route;
  final List<HitView> Function(String query) searchLibrary;

  @override
  State<ReferenceSearch> createState() => _ReferenceSearchState();
}

class _ReferenceSearchState extends State<ReferenceSearch> {
  final _query = TextEditingController();
  RouteView? _routed;
  List<HitView>? _hits;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _find() {
    final q = _query.text.trim();
    if (q.isEmpty) {
      setState(() {
        _routed = null;
        _hits = null;
      });
      return;
    }
    final r = widget.route(q);
    setState(() {
      if (r.mode == 'cards') {
        // Повідомлення показуємо завжди: у кризового маршруту карток немає
        // зовсім, а на медичне запитання без картки лишається порада
        // телефонувати 103. Раніше без карток воно губилося.
        _routed = r;
        _hits = r.cards.isEmpty && r.topic != 'crisis'
            ? widget.searchLibrary(q)
            : null;
      } else {
        _routed = null;
        _hits = widget.searchLibrary(q);
      }
    });
  }

  void _open(HitView h) {
    if (h.kind == 'card') {
      final c = card(id: h.key.substring('card:'.length));
      if (c != null) openCard(context, c);
    } else {
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => DocScreen(docKey: h.key)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final b = BrandColors.of(context);
    final hits = _hits;
    final routed = _routed;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _query,
          textInputAction: TextInputAction.search,
          onSubmitted: (_) => _find(),
          decoration: InputDecoration(
            labelText: tr('Знайти в довідці', 'Search the guide'),
            hintText: tr(
              'Наприклад: кровотеча, опік, вода',
              'For example: bleeding, burn, water',
            ),
            border: const OutlineInputBorder(),
            suffixIcon: IconButton(
              tooltip: tr('Знайти', 'Search'),
              icon: const Icon(Icons.search),
              onPressed: _find,
            ),
          ),
        ),
        if (routed != null) ...[
          const SizedBox(height: 12),
          RoutedAnswer(route: routed),
        ],
        if (hits != null && hits.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              tr(
                'За запитом «${_query.text.trim()}» нічого не знайдено. '
                    'Спробуйте коротше слово.',
                'Nothing found for “${_query.text.trim()}”. Try a shorter word.',
              ),
              style: t.bodyMedium,
            ),
          ),
        if (hits != null)
          for (final h in hits.take(8))
            Card(
              margin: const EdgeInsets.only(top: 8),
              child: ListTile(
                leading: Icon(
                  h.kind == 'card' ? Icons.bolt : Icons.article_outlined,
                ),
                title: Text(h.title),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h.snippet,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      shortSource(h.source),
                      style: monoLabel(context, color: b.muted),
                    ),
                  ],
                ),
                trailing: const RowChevron(),
                onTap: () => _open(h),
              ),
            ),
      ],
    );
  }
}

/// Відповідь без моделі: повідомлення і картки з дослівним текстом джерела.
class RoutedAnswer extends StatelessWidget {
  const RoutedAnswer({super.key, required this.route});

  final RouteView route;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: scheme.secondaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: DialText(routeMessage(route), style: t.bodyLarge),
        ),
        for (final c in route.cards.map(cardIn))
          Card(
            margin: const EdgeInsets.only(top: 8),
            child: ListTile(
              leading: const Icon(Icons.bolt),
              title: Text(c.title),
              subtitle: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (c.summary != null) Text(c.summary!),
                  if (!c.reviewed) ...[
                    const SizedBox(height: 4),
                    UnreviewedBadge(who: c.reviewRequired),
                  ],
                ],
              ),
              trailing: const RowChevron(),
              onTap: () => openCard(context, c),
            ),
          ),
      ],
    );
  }
}
