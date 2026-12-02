import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/src/rust/api/packs.dart' show PackView, ProgressView;

const kindIcons = {
  'content': Icons.menu_book,
  'map': Icons.map,
  'model': Icons.memory,
};

String progressText(ProgressView? p) {
  if (p == null) return 'Підготовка…';
  final done = formatBytes(p.done.toInt());
  if (p.total == BigInt.zero) return 'Завантажено $done';
  final pct = (p.done / p.total * 100).clamp(0, 100).toStringAsFixed(0);
  return '$pct% · $done з ${formatBytes(p.total.toInt())}';
}

double? progressFraction(ProgressView? p) {
  if (p == null || p.total == BigInt.zero) return null;
  return (p.done / p.total).clamp(0.0, 1.0);
}

/// Рядок стану під назвою пакета: прогрес, «у черзі», помилка.
class PackStatusLine extends StatelessWidget {
  const PackStatusLine({super.key, required this.manager, required this.id});

  final DownloadManager manager;
  final String id;

  @override
  Widget build(BuildContext context) {
    final small = Theme.of(context).textTheme.bodySmall;
    final scheme = Theme.of(context).colorScheme;
    switch (manager.stateOf(id)) {
      case PackState.downloading:
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(
                value: progressFraction(manager.progress),
              ),
              const SizedBox(height: 4),
              Text(progressText(manager.progress), style: small),
            ],
          ),
        );
      case PackState.paused:
        final p = manager.current == id ? manager.progress : null;
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (p != null)
                LinearProgressIndicator(value: progressFraction(p)),
              const SizedBox(height: 4),
              Text(
                p == null ? 'Призупинено' : 'Призупинено · ${progressText(p)}',
                style: small,
              ),
            ],
          ),
        );
      case PackState.queued:
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text('У черзі', style: small),
        );
      case PackState.failed:
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            manager.error ?? 'Не вдалося завантажити',
            style: small?.copyWith(color: scheme.error),
          ),
        );
      case PackState.installed:
      case PackState.available:
      case PackState.update:
        return const SizedBox.shrink();
    }
  }
}

/// Кнопка праворуч від пакета: завантажити, пауза, продовжити, готово.
class PackActionIcon extends StatelessWidget {
  const PackActionIcon({super.key, required this.manager, required this.pack});

  final DownloadManager manager;
  final PackView pack;

  @override
  Widget build(BuildContext context) {
    final id = pack.id;
    return switch (manager.stateOf(id)) {
      PackState.installed => const Tooltip(
        message: 'Встановлено',
        child: Padding(
          padding: EdgeInsets.all(8),
          child: Icon(Icons.check_circle),
        ),
      ),
      PackState.downloading => IconButton(
        tooltip: 'Призупинити (продовжиться з місця зупинки)',
        icon: const Icon(Icons.pause),
        onPressed: manager.pause,
      ),
      PackState.paused || PackState.failed => IconButton(
        tooltip: 'Продовжити',
        icon: const Icon(Icons.play_arrow),
        onPressed: () => manager.enqueue([id]),
      ),
      PackState.queued => IconButton(
        tooltip: 'Прибрати з черги',
        icon: const Icon(Icons.close),
        onPressed: () => manager.remove(id),
      ),
      // Черга на паузі: нове лише стає в чергу, нічого само не вмикається.
      PackState.update ||
      PackState.available when manager.queuePaused => IconButton(
        tooltip: 'Додати до черги · ${formatBytes(pack.sizeBytes.toInt())}',
        icon: const Icon(Icons.playlist_add),
        onPressed: () => manager.addToQueue([id]),
      ),
      PackState.update => IconButton(
        tooltip: 'Оновити · ${formatBytes(pack.sizeBytes.toInt())}',
        icon: const Icon(Icons.update),
        onPressed: () => manager.enqueue([id]),
      ),
      PackState.available => IconButton(
        tooltip: 'Завантажити · ${formatBytes(pack.sizeBytes.toInt())}',
        icon: const Icon(Icons.download),
        onPressed: () => manager.enqueue([id]),
      ),
    };
  }
}

/// Велика кнопка завантаження одного пакета (на «Картах» і в «Помічнику»).
/// Сама відкриває каталог, показує розмір, прогрес і докачування.
class PackDownloadPanel extends StatefulWidget {
  const PackDownloadPanel({
    super.key,
    required this.manager,
    required this.find,
    required this.label,
  });

  final DownloadManager manager;

  /// Як знайти пакет у каталозі.
  final PackView? Function(DownloadManager m) find;

  /// Що завантажуємо, наприклад «карту «Київська»».
  final String label;

  @override
  State<PackDownloadPanel> createState() => _PackDownloadPanelState();
}

class _PackDownloadPanelState extends State<PackDownloadPanel> {
  @override
  void initState() {
    super.initState();
    widget.manager.ensureCatalog();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.manager,
      builder: (context, _) {
        final m = widget.manager;
        final p = widget.find(m);
        if (p == null) {
          return switch (m.catalogStatus) {
            CatalogStatus.loading || CatalogStatus.none => const Padding(
              padding: EdgeInsets.all(8),
              child: Center(child: CircularProgressIndicator()),
            ),
            CatalogStatus.failed => CatalogProblem(manager: m),
            CatalogStatus.ready => Text(
              'У каталозі поки немає: ${widget.label}.',
              textAlign: TextAlign.center,
            ),
          };
        }
        final state = m.stateOf(p.id);
        final size = formatBytes(p.sizeBytes.toInt());
        final Widget button = switch (state) {
          PackState.available ||
          PackState.update when m.queuePaused => OutlinedButton.icon(
            onPressed: () => m.addToQueue([p.id]),
            icon: const Icon(Icons.playlist_add),
            label: Text('Додати до черги ${widget.label} · $size'),
          ),
          PackState.available || PackState.update => FilledButton.icon(
            onPressed: () => m.enqueue([p.id]),
            icon: const Icon(Icons.download),
            label: Text('Завантажити ${widget.label} · $size'),
          ),
          PackState.downloading => OutlinedButton.icon(
            onPressed: m.pause,
            icon: const Icon(Icons.pause),
            label: const Text('Призупинити'),
          ),
          PackState.paused || PackState.failed => FilledButton.icon(
            onPressed: () => m.enqueue([p.id]),
            icon: const Icon(Icons.play_arrow),
            label: const Text('Продовжити завантаження'),
          ),
          PackState.queued => OutlinedButton.icon(
            onPressed: () => m.remove(p.id),
            icon: const Icon(Icons.close),
            label: const Text('У черзі · прибрати'),
          ),
          PackState.installed => const Text('Встановлено'),
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            button,
            PackStatusLine(manager: m, id: p.id),
            if (state == PackState.downloading)
              const Padding(
                padding: EdgeInsets.only(top: 8),
                child: Text(
                  'Можна перейти на інші вкладки, завантаження триває. '
                  'Якщо зв’язок пропаде, воно продовжиться з місця зупинки.',
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Каталог не відкрився: найчастіше немає інтернету.
class CatalogProblem extends StatelessWidget {
  const CatalogProblem({super.key, required this.manager});

  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          manager.catalogError ?? offlineError,
          style: TextStyle(color: scheme.error),
        ),
        const SizedBox(height: 8),
        const Text(
          'Інтернет потрібен лише раз, щоб завантажити файли. Без нього їх можна '
          'взяти з іншого телефона чи ПК з «Автономією» (вкладка «Обмін») або з флешки '
          '(«Пакети» → «З флешки чи файлу»).',
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => manager.loadCatalog(),
              icon: const Icon(Icons.refresh),
              label: const Text('Спробувати ще раз'),
            ),
            OutlinedButton.icon(
              onPressed: () => openReceiveFromOther(context),
              icon: const Icon(Icons.devices),
              label: const Text('Отримати з іншого пристрою'),
            ),
          ],
        ),
      ],
    );
  }
}

/// Поточне завантаження і черга: що качається, скільки вже збережено,
/// скільки лишилося, і одна головна дія (пауза або «Продовжити»).
class DownloadQueueCard extends StatelessWidget {
  const DownloadQueueCard({super.key, required this.manager});

  final DownloadManager manager;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: manager,
      builder: (context, _) {
        final m = manager;
        if (!m.hasWork) return const SizedBox.shrink();
        final t = Theme.of(context).textTheme;
        final scheme = Theme.of(context).colorScheme;
        final id = m.queue.first;
        final current = m.pack(id);
        final rest = m.queue.length - 1;
        final paused = m.paused;
        final size = current?.sizeBytes.toInt() ?? 0;
        final saved = m.savedBytes(id);
        // На паузі показуємо збережене з диска: після перезапуску прогресу
        // в пам'яті немає, а `.part` лишились.
        final status = !paused
            ? progressText(m.progress)
            : size > 0
            ? 'Збережено ${formatBytes(saved)} з ${formatBytes(size)}'
            : 'Призупинено';
        final fraction = !paused
            ? progressFraction(m.progress)
            : size > 0
            ? (saved / size).clamp(0.0, 1.0)
            : null;
        final action = paused
            ? FilledButton.icon(
                onPressed: m.resume,
                icon: const Icon(Icons.play_arrow),
                label: Text(
                  m.restored ? 'Продовжити з місця зупинки' : 'Продовжити',
                ),
              )
            : OutlinedButton.icon(
                onPressed: m.pause,
                icon: const Icon(Icons.pause),
                label: const Text('Пауза'),
              );
        return Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Wrap, а не Row: з великим шрифтом кнопка переходить під
                // заголовок, а не стискає його до кількох літер.
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(paused ? Icons.pause_circle : Icons.downloading),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            paused
                                ? 'Завантаження призупинено'
                                : 'Завантаження',
                            style: t.titleMedium,
                          ),
                        ),
                      ],
                    ),
                    action,
                    // Передумали щодо великого файла: без цього призупинений
                    // пакет повертався б після кожного перезапуску.
                    if (paused)
                      TextButton(
                        onPressed: () => m.remove(id),
                        child: const Text('Прибрати з черги'),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(current?.title ?? id),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: fraction),
                const SizedBox(height: 4),
                Text(status, style: t.bodySmall),
                const SizedBox(height: 4),
                // До відкриття каталогу розмірів ще немає: не пишемо «0 Б».
                if (rest > 0 || m.catalogStatus == CatalogStatus.ready)
                  Text(
                    [
                      if (rest > 0) 'Далі в черзі: $rest',
                      if (m.catalogStatus == CatalogStatus.ready)
                        'лишилося завантажити ${formatBytes(m.queuedBytes)}',
                    ].join(' · '),
                    style: t.bodySmall,
                  ),
                if (m.error != null) ...[
                  const SizedBox(height: 8),
                  Text(m.error!, style: TextStyle(color: scheme.error)),
                  const Text(
                    'Уже завантажене не пропаде: натисніть «Продовжити», коли з’явиться зв’язок.',
                  ),
                ] else if (paused)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      'Нове з каталогу стане в кінець черги й почнеться після «Продовжити».',
                      style: t.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// «Усе потрібне одним натиском»: карта своєї області, медична
/// енциклопедія і модель ШІ, з розміром і галочками.
class RecommendedSetCard extends StatefulWidget {
  const RecommendedSetCard({
    super.key,
    required this.manager,
    required this.prefs,
    this.onStarted,
    this.elevated = true,
    this.intro,
  });

  final DownloadManager manager;
  final DownloadPrefs? prefs;
  final VoidCallback? onStarted;
  final bool elevated;

  /// Вступ над карткою; знає, чи є в наборі модель ШІ.
  final Widget Function(bool offersModel)? intro;

  @override
  State<RecommendedSetCard> createState() => _RecommendedSetCardState();
}

class _RecommendedSetCardState extends State<RecommendedSetCard> {
  String? _region;

  /// Карти, з яких людина зняла галочку.
  final Set<String> _skipped = {};

  /// Додаткове (енциклопедія, модель ШІ), яке людина позначила сама. За
  /// замовчуванням качаємо лише карту: на що витратити гігабайти, людина
  /// вирішує свідомо.
  final Set<String> _picked = {};

  /// Людина натиснула «Змінити» біля області.
  bool _choosing = false;
  final _query = TextEditingController();

  bool _on(PackView p) =>
      p.kind == 'map' ? !_skipped.contains(p.id) : _picked.contains(p.id);

  @override
  void initState() {
    super.initState();
    _region = widget.prefs?.region;
    widget.manager.ensureCatalog();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _setRegion(String? r) {
    setState(() {
      _region = r;
      _choosing = false;
      _query.clear();
    });
    widget.prefs?.region = r;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.manager,
      builder: (context, _) {
        final m = widget.manager;
        final intro = widget.intro?.call(
          m.catalogStatus == CatalogStatus.ready &&
              m.recommendedSet().any((p) => p.kind == 'model'),
        );
        final card = _body(context);
        final body = intro == null
            ? card
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [intro, card],
              );
        return widget.elevated
            ? Card(
                margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Padding(padding: const EdgeInsets.all(16), child: body),
              )
            : body;
      },
    );
  }

  Widget _body(BuildContext context) {
    final m = widget.manager;
    final t = Theme.of(context).textTheme;
    final header = Text(
      'Усе потрібне для роботи без інтернету',
      style: t.titleMedium,
    );
    if (m.catalogStatus == CatalogStatus.failed) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 8),
          CatalogProblem(manager: m),
        ],
      );
    }
    if (m.catalogStatus != CatalogStatus.ready) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 12),
          const LinearProgressIndicator(),
          const SizedBox(height: 8),
          const Text('Відкриваємо каталог…'),
        ],
      );
    }
    final regions = m.mapRegions;
    // Картку на «Пакетах» створено ще до вибору на екрані «Вітаємо», тож
    // область беремо з налаштувань щоразу, а якщо її немає — з уже
    // встановленої карти.
    final wanted =
        _region ??
        widget.prefs?.region ??
        m.catalog
            .where((p) => p.kind == 'map' && p.installed && p.region != null)
            .map((p) => p.region)
            .firstOrNull;
    final region = regions.any((r) => r.$1 == wanted) ? wanted : null;
    final set = m.recommendedSet(regionId: region);
    final maps = [
      for (final p in set)
        if (p.kind == 'map') p,
    ];
    final extras = [
      for (final p in set)
        if (p.kind != 'map') p,
    ];
    final todo = [
      for (final p in set)
        if (_on(p) && m.stateOf(p.id) != PackState.installed) p,
    ];
    var total = 0;
    var saved = 0;
    for (final p in todo) {
      total += p.sizeBytes.toInt();
      saved += m.savedBytes(p.id);
    }
    // Докачка: місце потрібне лише під те, чого ще немає на диску.
    final need = total - saved;
    final free = m.freeDisk;
    final tooBig = free != null && free > 0 && need + 200e6 > free;
    // «Усе вже є» лише тоді, коли справді встановлено кожен пакет набору.
    final allDone =
        set.isNotEmpty &&
        region != null &&
        set.every((p) => m.stateOf(p.id) == PackState.installed);
    final picking = region == null || _choosing;

    Widget tile(PackView p, {String? hint}) {
      final installed = m.stateOf(p.id) == PackState.installed;
      final have = installed ? 0 : m.savedBytes(p.id);
      return CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        value: installed || _on(p),
        onChanged: installed
            ? null
            : (v) => setState(() {
                final bucket = p.kind == 'map' ? _skipped : _picked;
                // Для карти список — зняті, для решти — позначені.
                if ((v == true) == (p.kind == 'map')) {
                  bucket.remove(p.id);
                } else {
                  bucket.add(p.id);
                }
              }),
        secondary: Icon(kindIcons[p.kind] ?? Icons.inventory_2),
        title: Text(_label(p)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                installed ? 'Встановлено' : formatBytes(p.sizeBytes.toInt()),
                if (have > 0) 'вже збережено ${formatBytes(have)}',
                if (!installed && hint != null) hint,
              ].join(' · '),
            ),
            PackStatusLine(manager: m, id: p.id),
          ],
        ),
      );
    }

    String? hint(PackView p) => switch (p.kind) {
      'model' =>
        m.modelByDefault
            ? 'підходить для цього пристрою'
            : 'на цьому пристрої працюватиме повільно',
      _ => null,
    };

    final q = _query.text.trim().toLowerCase();
    final found = [
      for (final r in regions)
        if (q.isEmpty || r.$2.toLowerCase().contains(q)) r,
    ];
    final regionTitle = regions
        .where((r) => r.$1 == region)
        .map((r) => r.$2)
        .firstOrNull;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        const SizedBox(height: 4),
        const Text(
          'Почніть з карти своєї області: вона працює без інтернету. '
          'Файли завантажаться по черзі, перерване продовжиться з місця зупинки.',
        ),
        const SizedBox(height: 12),
        if (picking) ...[
          TextField(
            controller: _query,
            decoration: const InputDecoration(
              labelText: 'Знайдіть свою область',
              hintText: 'Наприклад, Львівська',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          if (found.isEmpty)
            Text('Такої області в каталозі немає.', style: t.bodyMedium)
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in found)
                  ActionChip(
                    avatar: r.$1 == region
                        ? const Icon(Icons.check, size: 18)
                        : null,
                    label: Text(r.$2),
                    onPressed: () => _setRegion(r.$1),
                  ),
              ],
            ),
          if (region != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _choosing = false),
                child: const Text('Скасувати'),
              ),
            ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: Text('Ваша область: $regionTitle', style: t.titleSmall),
              ),
              TextButton(
                onPressed: () => setState(() => _choosing = true),
                child: const Text('Змінити'),
              ),
            ],
          ),
          for (final p in maps) tile(p),
          if (region == 'kyivska')
            Text(
              'Місто Київ має окремий файл карти, тож тут дві карти: області й міста.',
              style: t.bodySmall,
            ),
          if (region == 'kyiv')
            Text(
              'Це карта лише міста. Карта Київської області лежить в окремому файлі: '
              'натисніть «Змінити» й виберіть «Київська», щоб мати обидві.',
              style: t.bodySmall,
            ),
          if (extras.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Додати ще', style: t.titleSmall),
            for (final p in extras) tile(p, hint: hint(p)),
          ],
        ],
        const SizedBox(height: 8),
        if (allDone)
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.check_circle),
            title: Text('Усе рекомендоване вже на пристрої.'),
          )
        else if (!picking) ...[
          if (todo.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Нічого не вибрано'),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                [
                  if (saved > 0) 'Вже збережено ${formatBytes(saved)}',
                  'Ще завантажити ${formatBytes(need)}',
                  if (free != null && free > 0) 'вільно ${formatBytes(free)}',
                ].join(' · '),
                style: t.bodySmall,
              ),
            ),
          if (tooBig)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                'Замало місця: ще завантажити ${formatBytes(need)}, вільно ${formatBytes(free)}. '
                'Зніміть галочку з чогось великого (наприклад, моделі ШІ).',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          FilledButton.icon(
            onPressed: todo.isEmpty || tooBig
                ? null
                : () {
                    final ids = [for (final p in todo) p.id];
                    // Призупинену чергу не вмикаємо мовчки: нове стає в
                    // кінець, «Продовжити» людина натискає сама.
                    if (m.queuePaused) {
                      m.addToQueue(ids);
                    } else {
                      m.enqueue(ids);
                    }
                    widget.onStarted?.call();
                  },
            icon: Icon(m.queuePaused ? Icons.playlist_add : Icons.download),
            label: Text(
              [
                m.queuePaused ? 'Додати до черги' : 'Завантажити вибране',
                if (todo.isNotEmpty) formatBytes(need),
              ].join(' · '),
            ),
          ),
          if (need > 1e9)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Великі файли краще качати через Wi‑Fi. Застосунок не закривайте, '
                'доки йде завантаження.',
                style: t.bodySmall,
              ),
            ),
        ],
      ],
    );
  }

  String _label(PackView p) => switch (p.kind) {
    'model' => 'Помічник ШІ: ${p.title}',
    _ => p.title,
  };
}
