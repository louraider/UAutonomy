import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Список рядків у файлі теки даних (по рядку на запис). Без теки
/// (тести вигляду) живе лише в пам'яті.
class SavedList {
  SavedList(this.fileName);

  final String fileName;
  final items = ValueNotifier<List<String>>(const []);
  File? _file;

  Future<void> init(String dataDir) async {
    _file = File('$dataDir/$fileName');
    try {
      final f = _file!;
      if (await f.exists()) {
        items.value = [
          for (final l in (await f.readAsString()).split('\n'))
            if (l.trim().isNotEmpty) l.trim(),
        ];
      }
    } catch (_) {}
  }

  void set(List<String> v) {
    items.value = List.unmodifiable(v);
    try {
      _file?.writeAsStringSync(v.join('\n'));
    } catch (_) {}
  }
}

/// Картки, які людина відкривала останніми: найсвіжіша перша.
class RecentCards {
  RecentCards._();

  static final list = SavedList('recent_cards.txt');
  static const keep = 3;

  static void opened(String id) {
    set([id, ...list.items.value.where((x) => x != id)].take(keep).toList());
  }

  static void set(List<String> v) => list.set(v);
}

/// Відмітки чек-листа тривожного рюкзака.
final goBagChecks = SavedList('go_bag.txt');
