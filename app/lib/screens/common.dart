import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uautonomy/l10n.dart';

/// Позначка для матеріалів, які ще не перевірив фахівець. Спокійна,
/// сіро-блакитна: жовтий колір тут читався як попередження про збій, а
/// жовтим у застосунку позначено лише екстрені номери.
class UnreviewedBadge extends StatelessWidget {
  const UnreviewedBadge({super.key, this.who, this.plain = false});

  final String? who;

  /// Рядком без тла: на картці, де плашка сперечалася з кроками.
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final label = switch (who) {
      'medic' => tr('Не перевірено лікарем', 'Not yet checked by a doctor'),
      'deminer' => tr('Не перевірено сапером', 'Not yet checked by a deminer'),
      _ => tr('Не перевірено фахівцем', 'Not yet checked by a specialist'),
    };
    return Container(
      padding: plain
          ? const EdgeInsets.symmetric(vertical: 6)
          : const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: plain ? null : scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                color: scheme.onSurfaceVariant,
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

/// Пояснення, яку модель ШІ радимо. Ядро пише його українською й зі
/// знаком «≈», якого немає в шрифті застосунку; тут текст складається
/// заново мовою інтерфейсу.
String recommendationText(String reason) {
  final low = RegExp(r'^На пристрої ([\d.]+) ГБ ОЗП: цього замало')
      .firstMatch(reason);
  if (low != null) {
    final ram = low[1];
    return tr(
      'На пристрої $ram ГБ пам’яті: цього замало для ШІ. Довідка, пошук і карти працюють повністю.',
      'This device has $ram GB of memory, not enough for AI. The guide, search and maps work fully.',
    );
  }
  final best = RegExp(
    r'^([\d.]+) ГБ ОЗП: рекомендуємо (.+) \(≈([\d.]+) ГБ\)\.$',
  ).firstMatch(reason);
  if (best != null) {
    final ram = best[1];
    final model = modelTitle(best[2]!);
    final size = best[3];
    return tr(
      'Пам’яті $ram ГБ: радимо $model, файл близько $size ГБ.',
      '$ram GB of memory: we recommend $model, a file of about $size GB.',
    );
  }
  final slow = RegExp(r'^([\d.]+) ГБ ОЗП: (.+) запуститься').firstMatch(reason);
  if (slow != null) {
    final ram = slow[1];
    final model = modelTitle(slow[2]!);
    return tr(
      'Пам’яті $ram ГБ: $model запуститься, але може працювати повільно.',
      '$ram GB of memory: $model will run, but may be slow.',
    );
  }
  return reason;
}

/// Назва моделі мовою інтерфейсу: каталог дописує українською, для чого
/// вона («(ПК)», «(телефон)»).
String modelTitle(String title) {
  if (!isEn) return title;
  const words = {
    '(слабкий ПК)': '(low-end PC)',
    '(ПК)': '(PC)',
    '(телефон)': '(phone)',
    '(лише вручну)': '(manual only)',
  };
  var out = title;
  words.forEach((uk, en) => out = out.replaceAll(uk, en));
  return out;
}

/// Коротке джерело для рядка під результатом пошуку: «Наказ МОЗ № 441
/// від 09.03.2022, Порядок при…» обрізалось посередині слова. Англійською
/// назви документів не перекладаємо, лише хто видав.
String shortSource(String source) {
  var s = source.split(';').first.trim();
  if (s.startsWith('Наказ МОЗ')) s = s.split(',').first.trim();
  if (!isEn) return s;
  const orgs = {
    'Наказ МОЗ № 441': 'Health Ministry Order 441',
    'МОЗ': 'Ministry of Health of Ukraine',
    'Центр громадського здоров': 'Public Health Center of Ukraine',
    'ДСНС': 'State Emergency Service of Ukraine',
    'Листівка ДСНС': 'State Emergency Service of Ukraine',
    'Пам\'ятка «Що робити, коли чутно сигнал':
        'State Emergency Service of Ukraine',
    '«Дії населення': 'State Emergency Service of Ukraine',
    'КМДА': 'Kyiv City Administration',
    'ЮНІСЕФ': 'UNICEF Ukraine',
    'ОДА (Одеса)': 'Odesa Regional Administration',
  };
  for (final e in orgs.entries) {
    if (s.startsWith(e.key)) return e.value;
  }
  return 'Source in Ukrainian';
}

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
  // Решта мережевих збоїв (сертифікат, відповідь сервера, обрив): людині
  // не потрібні подробиці на кшталт «io: invalid peer certificate».
  if (lower.startsWith('помилка мережі')) return networkError;
  if (lower.contains('пошкоджено або підмінено')) {
    return tr(
      'Файл завантажився з помилкою. Спробуйте ще раз: завантаження продовжиться з того ж місця.',
      'The file did not download correctly. Try again: the download will continue where it stopped.',
    );
  }
  if (lower.startsWith('пакет не пройшов перевірку підпису')) {
    return tr(
      'Цей пакет не від «Автономії» або його змінили, тож ми його не встановили.',
      'This pack is not from Autonomy or has been changed, so it was not installed.',
    );
  }
  if (lower.startsWith('помилка файлу')) {
    return tr(
      'Не вдалося записати чи прочитати файл. Перевірте, чи є вільне місце.',
      'Could not read or write a file. Check that there is free space.',
    );
  }
  return s;
}

/// Мережа є, але з сервером не склалося: обмежений Wi-Fi із входом через
/// сторінку, фільтр провайдера чи сервер тимчасово недоступний.
String get networkError => tr(
  'Не вдалося з’єднатися з сервером. Якщо це Wi-Fi із входом через сторінку, спершу увійдіть у браузері. Або спробуйте іншу мережу чи пізніше.',
  'Could not reach the server. If this Wi-Fi needs you to sign in on a web page, do that in the browser first. Or try another network or later.',
);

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
