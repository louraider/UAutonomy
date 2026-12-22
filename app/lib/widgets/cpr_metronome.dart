import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/emergency_tools.dart';

/// Картки з реанімацією і скільки натискань перед двома вдихами.
const cprCards = {'fa-cpr-adult': 30, 'fa-drowning': 30, 'fa-cpr-child': 15};

/// Темп натискань: середина рекомендованих 100–120 за хвилину.
const cprPerMinute = 110;

/// Стан лічильника без таймерів, щоб його можна було перевірити тестом.
class CprCount {
  CprCount({required this.perCycle, this.onlyCompressions = false});

  final int perCycle;
  bool onlyCompressions;

  /// Номер натискання в циклі (1…perCycle), 0 — ще не почали.
  int press = 0;

  /// Повних циклів «натискання + вдихи».
  int cycles = 0;

  /// Час на два вдихи: натискань не рахуємо.
  bool breathing = false;

  /// Наступний удар метронома. Повертає true, якщо час на вдихи.
  bool beat() {
    if (breathing) return true;
    if (onlyCompressions) {
      press = press % perCycle + 1;
      return false;
    }
    if (press == perCycle) {
      press = 0;
      cycles++;
      breathing = true;
      return true;
    }
    press++;
    return false;
  }

  void resume() => breathing = false;
}

/// Кнопка в картці, що відкриває метроном.
class CprMetronomeButton extends StatelessWidget {
  const CprMetronomeButton({super.key, required this.perCycle});

  final int perCycle;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: FilledButton.tonalIcon(
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CprMetronome(perCycle: perCycle),
        ),
      ),
      icon: const Icon(Icons.favorite_outline),
      label: Text(tr('Метроном натискань', 'Compression metronome')),
    ),
  );
}

/// Ритм 110 за хвилину: блимання, вібрація і клацання, лічильник
/// натискань, пауза на два вдихи і нагадування мінятися кожні 2 хвилини.
class CprMetronome extends StatefulWidget {
  const CprMetronome({super.key, required this.perCycle});

  final int perCycle;

  @override
  State<CprMetronome> createState() => _CprMetronomeState();
}

class _CprMetronomeState extends State<CprMetronome> {
  late final _count = CprCount(perCycle: widget.perCycle);
  Timer? _beat;
  Timer? _breath;
  Timer? _unflash;
  final _clock = Stopwatch()..start();
  bool _flash = false;

  /// Скільки секунд дати на два вдихи, перш ніж ритм продовжиться сам.
  static const _breathSeconds = 8;
  int _breathLeft = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _beat?.cancel();
    _beat = Timer.periodic(
      const Duration(microseconds: 60000000 ~/ cprPerMinute),
      (_) => _tick(),
    );
  }

  void _tick() {
    if (!mounted) return;
    final breathe = _count.beat();
    if (breathe) {
      if (_breath == null) _startBreaths();
      return;
    }
    HapticFeedback.mediumImpact();
    SystemSound.play(SystemSoundType.click);
    setState(() => _flash = true);
    _unflash?.cancel();
    _unflash = Timer(const Duration(milliseconds: 120), () {
      if (mounted) setState(() => _flash = false);
    });
  }

  void _startBreaths() {
    HapticFeedback.heavyImpact();
    setState(() => _breathLeft = _breathSeconds);
    _breath = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _breathLeft--);
      if (_breathLeft <= 0) _resume();
    });
  }

  void _resume() {
    _breath?.cancel();
    _breath = null;
    setState(_count.resume);
  }

  @override
  void dispose() {
    _beat?.cancel();
    _breath?.cancel();
    _unflash?.cancel();
    super.dispose();
  }

  String _elapsed() {
    final s = _clock.elapsed.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final minutes = _clock.elapsed.inSeconds ~/ 60;
    // Кожні 2 хвилини перші 15 секунд: час мінятися.
    final swap =
        minutes >= 2 && minutes.isEven && _clock.elapsed.inSeconds % 120 < 15;
    final breathing = _count.breathing;
    // Дуже великий шрифт: ритм нагорі, пояснення під ним, інакше лічильник
    // опинився б за краєм екрана.
    final large = MediaQuery.textScalerOf(context).scale(16) > 16 * 1.3;
    final intro = Text(
      tr(
        'Натискайте в такт: $cprPerMinute за хвилину, '
            'на глибину 5–6 см (дитині на третину грудної клітки).',
        'Press to the beat: $cprPerMinute a minute, 5–6 cm '
            'deep (for a child, a third of the chest depth).',
      ),
      style: t.bodyLarge,
      textAlign: TextAlign.center,
    );
    final rhythm = Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _circle),
        child: Center(
          heightFactor: 1,
          child: breathing ? _breaths(t) : _counter(t, scheme),
        ),
      ),
    );
    return KeepScreenOn(
      child: Scaffold(
        appBar: pageBar(
          context,
          title: Text(tr('Метроном реанімації', 'CPR metronome')),
        ),
        body: ContentWidth(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: breathing ? _resume : null,
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(0, box.maxHeight - 32),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        if (!large) intro,
                        rhythm,
                        Column(
                          children: [
                            if (swap)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Text(
                                  tr(
                                    'Минуло $minutes хв. Якщо є помічник, поміняйтеся.',
                                    '$minutes min passed. If someone can help, swap.',
                                  ),
                                  style: t.titleMedium?.copyWith(
                                    color: scheme.error,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            Text(
                              tr(
                                'Час ${_elapsed()} · циклів ${_count.cycles}',
                                'Time ${_elapsed()} · cycles ${_count.cycles}',
                              ),
                              style: t.titleMedium,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            if (large) intro,
                            SwitchListTile(
                              value: _count.onlyCompressions,
                              onChanged: (v) => setState(() {
                                _count.onlyCompressions = v;
                                if (v) _resume();
                              }),
                              title: Text(
                                tr(
                                  'Лише натискання, без вдихів',
                                  'Compressions only, no breaths',
                                ),
                              ),
                              subtitle: Text(
                                tr(
                                  'Якщо немає маски чи іншого засобу захисту.',
                                  'If you have no face mask or other barrier.',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Найбільший діаметр кола; місце під нього стале, щоб решта не стрибала.
  static const _circle = 220.0;

  Widget _counter(TextTheme t, ColorScheme scheme) => AnimatedContainer(
    duration: const Duration(milliseconds: 80),
    width: _flash ? _circle : 190,
    height: _flash ? _circle : 190,
    padding: const EdgeInsets.all(24),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: _flash ? scheme.error : scheme.errorContainer,
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        '${_count.press}',
        style: t.displayLarge?.copyWith(
          fontWeight: FontWeight.w800,
          color: _flash ? scheme.onError : scheme.onErrorContainer,
        ),
      ),
    ),
  );

  Widget _breaths(TextTheme t) => Semantics(
    liveRegion: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            tr('2 вдихи', '2 breaths'),
            style: t.displayMedium?.copyWith(fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          tr(
            'Натискання продовжаться через '
                '$_breathLeft с. Торкніться екрана, '
                'щоб почати раніше.',
            'Compressions resume in $_breathLeft s. '
                'Tap the screen to start sooner.',
          ),
          style: t.bodyLarge,
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}
