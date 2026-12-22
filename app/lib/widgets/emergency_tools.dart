import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/l10n.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Не дає екрану згаснути, поки віджет на екрані. Руки зайняті
/// пораненим, і розблоковувати телефон посеред кроків нема коли.
/// Лічильник, бо картка і покрокове читання можуть бути відкриті разом.
class KeepScreenOn extends StatefulWidget {
  const KeepScreenOn({super.key, required this.child});

  final Widget child;

  /// Тести вимикають справжній виклик платформи.
  static bool enabled = true;

  static int _holders = 0;

  @override
  State<KeepScreenOn> createState() => _KeepScreenOnState();
}

class _KeepScreenOnState extends State<KeepScreenOn> {
  @override
  void initState() {
    super.initState();
    if (KeepScreenOn._holders++ == 0) _set(true);
  }

  @override
  void dispose() {
    if (--KeepScreenOn._holders == 0) _set(false);
    super.dispose();
  }

  void _set(bool on) {
    if (!KeepScreenOn.enabled) return;
    WakelockPlus.toggle(enable: on).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Кнопка на головній під номерами служб: одним дотиком на карту з
/// найближчими укриттями.
class NearestShelterBar extends StatelessWidget {
  const NearestShelterBar({super.key});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(48),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      onPressed: () => openNearestShelter(context),
      icon: const Icon(Icons.near_me),
      label: Text(tr('Найближче укриття', 'Nearest shelter')),
    ),
  );
}

/// Номери екстрених служб і лінії Lifeline Ukraine (7333) у тексті.
final _phone = RegExp(r'(?<![\d.,])(101|102|103|104|112|7333)(?![\d.,]?\d)');

/// Розбиває текст на шматки: звичайний текст і номери служб.
List<(String, bool)> splitPhones(String s) {
  final out = <(String, bool)>[];
  var at = 0;
  for (final m in _phone.allMatches(s)) {
    if (m.start > at) out.add((s.substring(at, m.start), false));
    out.add((m.group(0)!, true));
    at = m.end;
  }
  if (at < s.length) out.add((s.substring(at), false));
  return out;
}

/// Текст, у якому «103», «112» чи «7333» відкривають набирач (на телефоні).
class DialText extends StatefulWidget {
  const DialText(this.text, {super.key, this.style});

  final String text;
  final TextStyle? style;

  @override
  State<DialText> createState() => _DialTextState();
}

class _DialTextState extends State<DialText> {
  final _taps = <TapGestureRecognizer>[];

  bool get _phoneDevice =>
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  void _clear() {
    for (final r in _taps) {
      r.dispose();
    }
    _taps.clear();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _clear();
    final parts = splitPhones(widget.text);
    if (!_phoneDevice || parts.every((p) => !p.$2)) {
      return Text(widget.text, style: widget.style);
    }
    final link = TextStyle(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w700,
      decoration: TextDecoration.underline,
    );
    return Text.rich(
      TextSpan(
        style: widget.style,
        children: [
          for (final (s, isPhone) in parts)
            if (!isPhone)
              TextSpan(text: s)
            else
              TextSpan(
                text: s,
                style: link,
                semanticsLabel: tr('Набрати $s', 'Dial $s'),
                recognizer:
                    (TapGestureRecognizer()
                          ..onTap = () =>
                              launchUrl(Uri(scheme: 'tel', path: s))
                                  .catchError((_) {
                                    return false;
                                  }))
                        .also(_taps.add),
              ),
        ],
      ),
    );
  }
}

extension<T> on T {
  T also(void Function(T) f) {
    f(this);
    return this;
  }
}
