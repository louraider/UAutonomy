import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/downloads/download_widgets.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/widgets/brand.dart';

/// Вступ до набору для роботи без інтернету.
String prepareIntro({required bool offersModel}) => offersModel
    ? tr(
        'Карту області, медичну енциклопедію й помічника ШІ '
            'краще завантажити зараз, поки є зв’язок.',
        'Better download the regional map, the medical encyclopedia and the '
            'AI assistant now, while you have a connection.',
      )
    : tr(
        'Карту області й медичну енциклопедію краще завантажити зараз, '
            'поки є зв’язок.',
        'Better download the regional map and the medical encyclopedia now, '
            'while you have a connection.',
      );

/// Перший запуск. Термінові картки вже на пристрої, тож першою дією
/// пропонуємо відкрити довідку. Завантаження карти, енциклопедії й моделі
/// — друга дія: раніше людина бачила список на 3,7 ГБ і думала, що без
/// нього застосунок не працює.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({
    super.key,
    required this.manager,
    required this.prefs,
    required this.onDone,
  });

  final DownloadManager manager;
  final DownloadPrefs? prefs;

  /// `started` — людина запустила завантаження (тоді ведемо в «Пакети»).
  final void Function(bool started) onDone;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  bool _prepare = false;

  /// Людина саме вибирає область (крок 2), а не набір (крок 3).
  bool _picking = true;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final device = Platform.isAndroid || Platform.isIOS
        ? tr('телефоні', 'phone')
        : tr('комп’ютері', 'computer');
    return Scaffold(
      body: SafeArea(
        child: ContentWidth(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr('Вітаємо в «Автономії»', 'Welcome to Autonomy'),
                        style: t.headlineMedium,
                      ),
                    ),
                    const SizedBox(width: 12),
                    const BrandMark(size: 40),
                  ],
                ),
              ),
              _Steps(step: !_prepare ? 1 : (_picking ? 2 : 3)),
              const SizedBox(height: 16),
              Text(
                tr(
                  'Термінові картки вже на $device: кровотеча, опіки, '
                      'тривога, укриття, міни. Вони працюють без інтернету.',
                  'Emergency cards are already on your $device: bleeding, burns, '
                      'air raid alerts, shelters, mines. They work without the internet.',
                ),
                style: t.bodyLarge,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: () => widget.onDone(false),
                icon: const Icon(Icons.menu_book),
                label: Text(tr('Відкрити довідку', 'Open the guide')),
              ),
              const SizedBox(height: 12),
              if (!_prepare)
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  onPressed: () => setState(() => _prepare = true),
                  icon: const Icon(Icons.download),
                  label: Text(
                    tr(
                      'Підготувати до роботи без інтернету',
                      'Get ready to work offline',
                    ),
                  ),
                )
              else ...[
                const SizedBox(height: 8),
                RecommendedSetCard(
                  manager: widget.manager,
                  prefs: widget.prefs,
                  elevated: false,
                  onStarted: () => widget.onDone(true),
                  onPicking: (v) {
                    if (mounted && v != _picking) {
                      setState(() => _picking = v);
                    }
                  },
                  // Помічника згадуємо, лише коли каталог справді пропонує
                  // модель: на телефоні з 2–3 ГБ ОЗП її в наборі немає.
                  intro: (offersModel) => Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      prepareIntro(offersModel: offersModel),
                      style: t.bodyLarge,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Text(
                tr(
                  'Усе це можна завантажити й пізніше, на вкладці «Пакети».',
                  'You can also download all this later on the “Downloads” tab.',
                ),
                style: t.bodySmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                emergencyNote,
                style: t.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Три кроки першого запуску: людина бачить, скільки лишилося і що
/// перший крок, довідка, уже зроблено.
class _Steps extends StatelessWidget {
  const _Steps({required this.step});

  final int step;

  static List<String> get _names => [
    tr('Довідка вже працює', 'The guide already works'),
    tr('Ваша область', 'Your region'),
    tr('Що завантажити', 'What to download'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final label = tr(
      'Крок $step із 3: ${_names[step - 1]}',
      'Step $step of 3: ${_names[step - 1]}',
    );
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              for (var i = 1; i <= 3; i++) ...[
                if (i > 1) const SizedBox(width: 6),
                Expanded(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 250),
                    height: 6,
                    decoration: BoxDecoration(
                      color: i <= step
                          ? scheme.primary
                          : scheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Text(label, style: t.labelLarge),
        ],
      ),
    );
  }
}
