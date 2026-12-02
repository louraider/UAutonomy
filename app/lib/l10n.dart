import 'dart:convert';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:material_ui/material_ui.dart';

/// Мова інтерфейсу. Застосунок двомовний: українська для своїх, англійська
/// для іноземців, які приїхали в Україну (волонтери, журналісти, гості).
enum AppLang { uk, en }

/// Вибір у налаштуваннях: `null` — як у системі.
final appLangChoice = ValueNotifier<AppLang?>(null);

/// Мова, якою зараз показуємо інтерфейс і картки.
final appLang = ValueNotifier<AppLang>(systemLang());

AppLang get lang => appLang.value;
bool get isEn => appLang.value == AppLang.en;

/// Рядок інтерфейсу двома мовами. Обидва тексти поруч у коді, щоб
/// перекладене не розходилося з оригіналом і було видно, де перекладу бракує.
String tr(String uk, String en) => appLang.value == AppLang.en ? en : uk;

/// Мова за налаштуваннями пристрою. Українська, якщо вона є серед мов
/// системи; також для російської й білоруської: в Україні багато телефонів
/// досі з російською системою, і їхнім власникам українська ближча за
/// англійську. Решта бачить англійську.
AppLang systemLang([List<Locale>? locales]) {
  final ls = locales ?? PlatformDispatcher.instance.locales;
  for (final l in ls) {
    if (const {'uk', 'ru', 'be'}.contains(l.languageCode)) return AppLang.uk;
  }
  return AppLang.en;
}

/// Застосовує вибір: явна мова або мова системи.
void applyLang() {
  appLang.value = appLangChoice.value ?? systemLang();
}

/// Зберігає вибір мови в `settings.json` теки даних (поруч із темою).
class LangPrefs {
  LangPrefs(this.dir);

  final String dir;

  File get _file => File('$dir/settings.json');

  Map<String, dynamic> _read() {
    try {
      final v = jsonDecode(_file.readAsStringSync());
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    return {};
  }

  AppLang? get choice => switch (_read()['lang']) {
    'uk' => AppLang.uk,
    'en' => AppLang.en,
    _ => null,
  };

  set choice(AppLang? l) {
    try {
      _file.writeAsStringSync(
        jsonEncode({..._read(), 'lang': l?.name ?? 'system'}),
      );
    } catch (_) {}
  }

  /// Читає збережене, далі записує кожну зміну і стежить за мовою системи.
  void bind() {
    appLangChoice.value = choice;
    applyLang();
    appLangChoice.addListener(() {
      choice = appLangChoice.value;
      applyLang();
    });
    final d = PlatformDispatcher.instance;
    final prev = d.onLocaleChanged;
    d.onLocaleChanged = () {
      prev?.call();
      applyLang();
    };
  }
}

/// Перебудовує все дерево віджетів, не скидаючи стан (розмову з помічником,
/// відкриті вкладки). Рядки [tr] обчислюються в `build`, тож цього досить.
void rebuildAll(BuildContext context) {
  void mark(Element e) {
    e.markNeedsBuild();
    e.visitChildren(mark);
  }

  (context as Element).visitChildren(mark);
}

/// Локаль для системних підписів Flutter («Назад», «Копіювати»).
Locale get appLocale => Locale(appLang.value.name);

const supportedAppLocales = [Locale('uk'), Locale('en')];
