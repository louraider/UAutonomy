import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/content_lang.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/theme.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';
import 'package:uautonomy/widgets/speech.dart';

/// «Читати по кроках»: один крок на екран великим шрифтом, кнопки
/// «Назад» і «Далі» внизу під пальцем. Зручно, коли одна людина читає
/// вголос, а інша діє. Після кроків — чого не робити і номери служб.
class StepReader extends StatefulWidget {
  const StepReader({super.key, required this.card, this.speak = false});

  final CardView card;

  /// Одразу читати кроки вголос (кнопка «Слухати кроки»).
  final bool speak;

  @override
  State<StepReader> createState() => _StepReaderState();
}

class _StepReaderState extends State<StepReader> {
  int _i = 0;
  late bool _speaking = widget.speak;

  @override
  void initState() {
    super.initState();
    Speech.ensure().then((ok) {
      if (ok && _speaking && mounted) _say();
    });
  }

  @override
  void dispose() {
    if (_speaking) Speech.stop();
    super.dispose();
  }

  void _say() {
    final card = cardIn(widget.card);
    final steps = card.steps;
    Speech.speak(
      _i < steps.length
          ? stepSpeech(_i, steps[_i])
          : warningsSpeech(card.warnings),
    );
  }

  void _toggleSpeech() {
    setState(() => _speaking = !_speaking);
    _speaking ? _say() : Speech.stop();
  }

  /// Сторінок на одну більше за кроки: остання — застереження й SOS.
  int get _pages => cardIn(widget.card).steps.length + 1;

  void _go(int d) {
    final n = (_i + d).clamp(0, _pages - 1);
    if (n == _i) return;
    setState(() => _i = n);
    if (_speaking) _say();
  }

  @override
  Widget build(BuildContext context) {
    final card = cardIn(widget.card);
    final t = Theme.of(context).textTheme;
    final b = BrandColors.of(context);
    final last = _i == card.steps.length;
    // Телефон лежить поруч, а руки зайняті: текст має читатися з метра.
    // Довгий крок і вузький екран дрібніші, щоб не гортати.
    final narrow = MediaQuery.sizeOf(context).width < 380;
    final long = !last && card.steps[_i].length > 160;
    final size = narrow || long ? 28.0 : 34.0;
    final big = t.headlineSmall?.copyWith(
      fontFamily: textFont,
      fontWeight: FontWeight.w500,
      fontSize: size,
      height: 1.3,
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
        child: KeepScreenOn(
          child: Scaffold(
            appBar: pageBar(
              context,
              title: Text(card.title, maxLines: 1),
              actions: [
                ValueListenableBuilder(
                  valueListenable: Speech.available,
                  builder: (context, ok, _) => !ok
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: _speaking
                              ? tr('Не читати вголос', 'Stop reading aloud')
                              : tr('Читати вголос', 'Read aloud'),
                          isSelected: _speaking,
                          icon: const Icon(Icons.volume_off_outlined),
                          selectedIcon: const Icon(Icons.volume_up),
                          onPressed: _toggleSpeech,
                        ),
                ),
              ],
            ),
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
                      // Текст тут і так удвічі більший за звичайний. Ще вдвічі більший
                      // рве довгі слова посередині на вузькому екрані.
                      child: MediaQuery.withClampedTextScaling(
                        maxScaleFactor: 42 / size,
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
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Semantics(
                                      liveRegion: true,
                                      child: DialText(
                                        card.steps[_i],
                                        style: big,
                                      ),
                                    ),
                                    if (_i + 1 < card.steps.length) ...[
                                      const SizedBox(height: 36),
                                      Text(
                                        tr('Наступний крок', 'Next step'),
                                        style: t.titleSmall?.copyWith(
                                          color: b.muted,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        card.steps[_i + 1],
                                        style: t.bodyLarge?.copyWith(
                                          color: b.muted,
                                          fontSize: 19,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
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
                                last
                                    ? tr('Готово', 'Done')
                                    : tr('Далі', 'Next'),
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
      ),
    );
  }
}
