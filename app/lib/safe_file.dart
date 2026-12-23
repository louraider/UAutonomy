import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';

/// Записує особистий запис (медкартка, сімейний план, «Мої місця») так, щоб
/// збій посеред запису не зіпсував попередню версію: спершу тимчасовий файл
/// поруч, потім заміна. `null` видаляє файл. Повертає `false`, якщо запис не
/// вдався: екран має сказати про це людині, а не мовчати.
bool saveRecord(File file, String? text) {
  final tmp = File('${file.path}.tmp');
  try {
    if (text == null) {
      if (file.existsSync()) file.deleteSync();
      return true;
    }
    tmp.writeAsStringSync(text, flush: true);
    tmp.renameSync(file.path);
    return true;
  } catch (_) {
    try {
      if (tmp.existsSync()) tmp.deleteSync();
    } catch (_) {}
    return false;
  }
}

/// Запис не вдався: найчастіше на пристрої скінчилося місце.
void showSaveFailed(BuildContext context) => ScaffoldMessenger.of(context)
    .showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 10),
        content: Text(
          tr(
            'Не вдалося зберегти зміни. Перевірте, чи є на пристрої вільне '
                'місце, і спробуйте ще раз.',
            'Could not save the changes. Check that the device has free '
                'space and try again.',
          ),
        ),
      ),
    );
