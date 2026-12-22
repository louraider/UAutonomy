import 'package:flutter/widgets.dart';

final _long = RegExp('[А-ЯҐЄІЇа-яґєії’\']{15,}');

/// Межа складу: перед приголосною, за якою йде голосна. Букви «дж» і «дз»
/// й збіги на кшталт «пр» не розриваємо, від краю слова лишаємо щонайменше три букви.
final _syllable = RegExp(
  '(?<=[А-ЯҐЄІЇа-яґєії’\']{3})(?<!д(?=[жз]))(?<![бпгкдтвф](?=[рл]))'
  '(?=(?:[бпгкдтвф][рл]|[бвгґджзклмнпрстфхцчшщ])[аеєиіїоуюя][а-яґєії’\']+)',
);

/// Місця для переносу в довгих словах («вибухонебезпечний»). З великим
/// шрифтом таке слово не вміщається в рядок і рвалося посеред складу без
/// дефіса. Зі звичайним шрифтом текст лишається, як є.
String softWrap(BuildContext context, String text) =>
    MediaQuery.textScalerOf(context).scale(16) > 20 ? hyphenate(text) : text;

@visibleForTesting
String hyphenate(String text) =>
    text.replaceAllMapped(_long, (m) => m[0]!.replaceAll(_syllable, '\u00AD'));
