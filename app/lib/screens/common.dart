import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uautonomy/l10n.dart';

/// Позначка для матеріалів, які ще не перевірив фахівець.
class UnreviewedBadge extends StatelessWidget {
  const UnreviewedBadge({super.key, this.who});

  final String? who;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = switch (who) {
      'medic' => tr('Не перевірено лікарем', 'Not yet checked by a doctor'),
      'deminer' => tr(
        'Ще не перевірено сапером',
        'Not yet checked by a deminer',
      ),
      _ => tr('Ще не перевірено фахівцем', 'Not yet checked by a specialist'),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.info_outline, size: 16, color: scheme.onTertiaryContainer),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: scheme.onTertiaryContainer,
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String get emergencyNote => tr(
  'У небезпеці телефонуйте 112 (103 швидка, 101 ДСНС).',
  'In an emergency call 112 (103 ambulance, 101 rescue service).',
);

String formatBytes(num bytes) {
  if (bytes >= 1e9) {
    return '${(bytes / 1e9).toStringAsFixed(1)} ${tr('ГБ', 'GB')}';
  }
  if (bytes >= 1e6) {
    return '${(bytes / 1e6).toStringAsFixed(0)} ${tr('МБ', 'MB')}';
  }
  return '${(bytes / 1e3).toStringAsFixed(0)} ${tr('КБ', 'KB')}';
}

void showError(BuildContext context, Object e) {
  final text = errorText(e);
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 6)),
  );
}

const _ukAlphabet = 'абвгґдеєжзиіїйклмнопрстуфхцчшщьюя';

/// Порівняння за українською абеткою. Звичайне `compareTo` порівнює коди
/// символів, і «І» (U+0406) стає перед «А»: Івано-Франківська була першою
/// у списку областей.
int compareUk(String a, String b) {
  final x = a.toLowerCase();
  final y = b.toLowerCase();
  for (var i = 0; i < x.length && i < y.length; i++) {
    final r = _ukRank(x[i]).compareTo(_ukRank(y[i]));
    if (r != 0) return r;
  }
  return x.length.compareTo(y.length);
}

int _ukRank(String c) {
  final i = _ukAlphabet.indexOf(c);
  return i >= 0 ? 0x10000 + i : c.codeUnitAt(0);
}

String get offlineError => tr(
  'Немає зв’язку з мережею. Перевірте інтернет чи Wi-Fi і спробуйте ще раз.',
  'No network connection. Check the internet or Wi-Fi and try again.',
);

/// Текст помилки для людини. Помилки з Rust приходять як
/// «AnyhowException(помилка мережі: io: failed to lookup address…)», і
/// без інтернету людина бачила саме це.
String errorText(Object e) {
  var s = '$e'.trim();
  const wrapper = 'AnyhowException(';
  if (s.startsWith(wrapper) && s.endsWith(')')) {
    s = s.substring(wrapper.length, s.length - 1).trim();
  }
  final lower = s.toLowerCase();
  const offlineSigns = [
    'failed to lookup address',
    'no address associated',
    'network is unreachable',
    'dns error',
    'connection refused',
    'connection reset',
    'timed out',
  ];
  if (offlineSigns.any(lower.contains)) return offlineError;
  return s;
}

/// Повертає локальний шлях до вибраного файлу. На Android вибір часто
/// дає лише content://, тоді копіюємо потоком у [destDir].
Future<String> localPathFor(PlatformFile f, String destDir) async {
  final p = f.path;
  if (p != null) return p;
  await Directory(destDir).create(recursive: true);
  final out = File('$destDir/${f.name}');
  final sink = out.openWrite();
  try {
    await sink.addStream(f.readAsByteStream());
  } finally {
    await sink.close();
  }
  return out.path;
}

/// На Android file_picker уже скопіював вибраний файл у кеш застосунку
/// (`cache/file_picker/…`), а імпорт моделі копіював його ще раз. На модель
/// 3 ГБ треба було ще 6 ГБ вільного місця: на дешевому телефоні диск
/// заповнювався, система чистила кеш посеред копіювання, і модель не
/// додавалась. Тож цю копію просто переносимо в [destDir] (той самий диск).
Future<String> moveFromPickerCache(String path, String destDir) async {
  if (!Platform.isAndroid || !path.contains('/cache/file_picker/')) {
    return path;
  }
  await Directory(destDir).create(recursive: true);
  final dest = '$destDir/${path.split('/').last}';
  try {
    return (await File(path).rename(dest)).path;
  } on FileSystemException {
    return path;
  }
}

/// Прибирає копії файлів, які iOS зробив для FilePicker у тимчасовій теці
/// застосунку. Пакети й моделі важать сотні мегабайтів і гігабайти.
Future<void> clearPickedCopies() async {
  try {
    await FilePicker.clearTemporaryFiles();
  } catch (_) {}
}

Future<String> appDataDir() async =>
    (await getApplicationSupportDirectory()).path;
