import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/brand.dart';

/// «Читати по кроках»: один крок на екран великим шрифтом, кнопки
/// «Назад» і «Далі» внизу під пальцем. Зручно, коли одна людина читає
/// вголос, а інша діє. Після кроків — чого не робити і номери служб.
class StepReader extends StatefulWidget {
  const StepReader({super.key, required this.card});

  final CardView card;

  @override
  State<StepReader> createState() => _StepReaderState();
}

class _StepReaderState extends State<StepReader> {
  int _i = 0;

  /// Сторінок на одну більше за кроки: остання — застереження й SOS.
  int get _pages => cardIn(widget.card).steps.length + 1;

  void _go(int d) {
    final n = (_i + d).clamp(0, _pages - 1);
    if (n != _i) setState(() => _i = n);
  }

  @override
  Widget build(BuildContext context) {
    final card = cardIn(widget.card);
    final t = Theme.of(context).textTheme;
    final b = BrandColors.of(context);
    final last = _i == card.steps.length;
    final big = t.headlineSmall?.copyWith(
      fontFamily: textFont,
      fontWeight: FontWeight.w500,
      fontSize: 28,
      height: 1.35,
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.space): () => _go(1),
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _go(-1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _go(-1),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          appBar: AppBar(title: Text(card.title, maxLines: 1)),
          body: SafeArea(
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          last
                              ? tr('Після кроків', 'After the steps')
                              : tr(
                                  'Крок ${_i + 1} із ${card.steps.length}',
                                  'Step ${_i + 1} of ${card.steps.length}',
                                ),
                          style: t.titleMedium?.copyWith(color: b.blue),
                        ),
                        if (!card.reviewed)
                          UnreviewedBadge(who: card.reviewRequired),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                    child: LinearProgressIndicator(value: (_i + 1) / _pages),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: last
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (card.warnings.isNotEmpty) ...[
                                  Text(
                                    tr('Чого не робити', 'Do not'),
                                    style: t.titleLarge?.copyWith(
                                      color: b.danger,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  for (final w in card.warnings)
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: 12,
                                      ),
                                      child: Text(
                                        w,
                                        style: big?.copyWith(fontSize: 22),
                                      ),
                                    ),
                                  const SizedBox(height: 8),
                                ],
                                const SosBar(),
                              ],
                            )
                          : Semantics(
                              liveRegion: true,
                              child: Text(card.steps[_i], style: big),
                            ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                            ),
                            onPressed: _i == 0 ? null : () => _go(-1),
                            icon: const Icon(Icons.arrow_back),
                            label: Text(tr('Назад', 'Back')),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(56),
                            ),
                            onPressed: last
                                ? () => Navigator.of(context).pop()
                                : () => _go(1),
                            icon: Icon(
                              last ? Icons.check : Icons.arrow_forward,
                            ),
                            label: Text(
                              last ? tr('Готово', 'Done') : tr('Далі', 'Next'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
