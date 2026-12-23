import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/safe_file.dart';
import 'package:uautonomy/widgets/brand.dart' show flowButtonStyle;

/// Картки, де крок велить записати час накладання джгута.
const tourniquetCardIds = {'fa-bleeding', 'fa-amputation', 'fa-combat'};

/// Коли наклали джгут. Зберігається у файл, щоб час не зник, якщо
/// застосунок закриють або телефон перезавантажиться.
class TourniquetClock {
  TourniquetClock();

  static final instance = TourniquetClock();

  final appliedAt = ValueNotifier<DateTime?>(null);

  /// `false`: час видно на екрані, але на пристрій він не записався і
  /// зникне, якщо застосунок закриється.
  bool stored = true;
  File? _file;

  /// Годинник для тестів.
  DateTime Function() now = DateTime.now;

  Future<void> init(String dataDir) async {
    _file = File('$dataDir/tourniquet.txt');
    try {
      final f = _file!;
      if (await f.exists()) {
        appliedAt.value = DateTime.tryParse((await f.readAsString()).trim());
      }
    } catch (_) {}
  }

  void mark() {
    final t = now();
    stored = _save(t.toIso8601String());
    appliedAt.value = t;
  }

  void clear() {
    _save(null);
    stored = true;
    appliedAt.value = null;
  }

  bool _save(String? v) {
    final f = _file;
    return f == null || saveRecord(f, v);
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

/// «19:42», а якщо не сьогодні — «01.12 19:42».
String tourniquetTimeText(DateTime t, DateTime now) {
  final hm = '${_two(t.hour)}:${_two(t.minute)}';
  final sameDay =
      t.year == now.year && t.month == now.month && t.day == now.day;
  return sameDay ? hm : '${_two(t.day)}.${_two(t.month)} $hm';
}

/// «12 хв», «1 год 05 хв».
String elapsedText(Duration d) {
  final m = d.inMinutes;
  if (m < 60) return tr('$m хв', '$m min');
  return tr(
    '${m ~/ 60} год ${_two(m % 60)} хв',
    '${m ~/ 60} h ${_two(m % 60)} min',
  );
}

/// Записує час накладання джгута. Ховається, коли час уже записано: далі
/// його показує [TourniquetTimer].
class TourniquetButton extends StatelessWidget {
  const TourniquetButton({super.key, this.clock});

  final TourniquetClock? clock;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    style: flowButtonStyle,
    onPressed: (clock ?? TourniquetClock.instance).mark,
    icon: const Icon(Icons.timer_outlined, size: 20),
    label: Text(
      tr('Час джгута', 'Tourniquet time'),
      semanticsLabel: tr(
        'Наклали джгут? Запам’ятати час',
        'Tourniquet on? Save the time',
      ),
    ),
  );
}

/// Коли час записано: скільки минуло і кнопка «Скинути».
class TourniquetTimer extends StatefulWidget {
  const TourniquetTimer({super.key, this.clock});

  final TourniquetClock? clock;

  @override
  State<TourniquetTimer> createState() => _TourniquetTimerState();
}

class _TourniquetTimerState extends State<TourniquetTimer> {
  TourniquetClock get _c => widget.clock ?? TourniquetClock.instance;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _c.appliedAt.value != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _confirmClear() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Скинути час джгута?', 'Reset the tourniquet time?')),
        content: Text(
          tr(
            'Робіть це лише тоді, коли потерпілого вже передали медикам '
                'і час їм повідомили.',
            'Do this only once the casualty has been handed over to medics '
                'and they have been told the time.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Ні', 'No')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Скинути', 'Reset')),
          ),
        ],
      ),
    );
    if (ok == true) _c.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder(
      valueListenable: _c.appliedAt,
      builder: (context, at, _) {
        if (at == null) {
          return const SizedBox.shrink();
        }
        final now = _c.now();
        final time = tourniquetTimeText(at, now);
        final passed = now.difference(at);
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.errorContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.timer, color: scheme.onErrorContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        'Джгут накладено о $time',
                        'Tourniquet applied at $time',
                      ),
                      style: t.titleMedium?.copyWith(
                        color: scheme.onErrorContainer,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                tr(
                  'Минуло ${elapsedText(passed.isNegative ? Duration.zero : passed)}. '
                      'Напишіть час на джгуті або на видному місці й передайте медикам.',
                  '${elapsedText(passed.isNegative ? Duration.zero : passed)} ago. '
                      'Write the time on the tourniquet or somewhere visible and tell the medics.',
                ),
                style: t.bodyMedium?.copyWith(color: scheme.onErrorContainer),
              ),
              if (!_c.stored)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    tr(
                      'Час не зберігся на пристрої і зникне, якщо закрити '
                          'застосунок. Запишіть його зараз.',
                      'The time was not saved on the device and will be lost '
                          'if the app closes. Write it down now.',
                    ),
                    style: t.bodyMedium?.copyWith(
                      color: scheme.onErrorContainer,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: scheme.onErrorContainer,
                  ),
                  onPressed: _confirmClear,
                  child: Text(tr('Скинути', 'Reset')),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
