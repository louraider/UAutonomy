import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Вибрана тема: як у системі, світла чи темна. Уночі в укритті темна
/// потрібна й тоді, коли система світла.
final appThemeMode = ValueNotifier<ThemeMode>(ThemeMode.system);

/// Зберігає вибір теми у `settings.json` теки даних.
class ThemePrefs {
  ThemePrefs(this.dir);

  final String dir;

  File get _file => File('$dir/settings.json');

  Map<String, dynamic> _read() {
    try {
      final v = jsonDecode(_file.readAsStringSync());
      if (v is Map<String, dynamic>) return v;
    } catch (_) {}
    return {};
  }

  ThemeMode get mode => switch (_read()['theme']) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  set mode(ThemeMode m) {
    try {
      _file.writeAsStringSync(jsonEncode({..._read(), 'theme': m.name}));
    } catch (_) {}
  }

  /// Читає збережене і далі записує кожну зміну [appThemeMode].
  void bind() {
    appThemeMode.value = mode;
    appThemeMode.addListener(() => mode = appThemeMode.value);
  }
}
