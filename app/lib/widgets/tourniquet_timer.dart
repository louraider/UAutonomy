import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Картки, де крок велить записати час накладання джгута.
const tourniquetCardIds = {'fa-bleeding', 'fa-amputation', 'fa-combat'};

/// Коли наклали джгут. Зберігається у файл, щоб час не зник, якщо
/// застосунок закриють або телефон перезавантажиться.
class TourniquetClock {
  TourniquetClock();

  static final instance = TourniquetClock();

  final appliedAt = ValueNotifier<DateTime?>(null);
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
    appliedAt.value = t;
    _save(t.toIso8601String());
  }

  void clear() {
    appliedAt.value = null;
    _save(null);
  }

  void _save(String? v) {
    final f = _file;
    if (f == null) return;
    try {
      if (v == null) {
        if (f.existsSync()) f.deleteSync();
      } else {
        f.writeAsStringSync(v);
      }
    } catch (_) {}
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
  if (m < 60) return '$m хв';
  return '${m ~/ 60} год ${_two(m % 60)} хв';
}

/// Кнопка «Запам'ятати час джгута» і, коли час записано, скільки минуло.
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
        title: const Text('Скинути час джгута?'),
        content: const Text(
          'Робіть це лише тоді, коли потерпілого вже передали медикам '
          'і час їм повідомили.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Ні'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Скинути'),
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
          return Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: _c.mark,
              icon: const Icon(Icons.timer_outlined),
              label: const Text('Наклали джгут? Запам’ятати час'),
            ),
          );
        }
        final now = _c.now();
        final time = tourniquetTimeText(at, now);
        final passed = now.difference(at);
        return Container(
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
                      'Джгут накладено о $time',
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
                'Минуло ${elapsedText(passed.isNegative ? Duration.zero : passed)}. '
                'Напишіть час на джгуті або на видному місці й передайте медикам.',
                style: t.bodyMedium?.copyWith(color: scheme.onErrorContainer),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _confirmClear,
                  child: const Text('Скинути'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
