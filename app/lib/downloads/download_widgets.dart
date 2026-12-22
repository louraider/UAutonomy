import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/app_tabs.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/maps/overview_map.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/src/rust/api/packs.dart' show PackView, ProgressView;
import 'package:uautonomy/widgets/brand.dart';

const kindIcons = {
  'content': Icons.menu_book,
  'map': Icons.map,
  'model': Icons.memory,
};

/// Значок пакета: у пакета відео свій, решта за видом.
IconData packIcon(PackView p) => p.id == videoPackId
    ? Icons.ondemand_video
    : kindIcons[p.kind] ?? Icons.inventory_2;

String progressText(ProgressView? p) {
  if (p == null) return tr('Підготовка…', 'Preparing…');
  final done = formatBytes(p.done.toInt());
  if (p.total == BigInt.zero) {
    return tr('Завантажено $done', '$done downloaded');
  }
  final pct = (p.done / p.total * 100).clamp(0, 100).toStringAsFixed(0);
  return tr(
    '$pct% · $done з ${formatBytes(p.total.toInt())}',
    '$pct% · $done of ${formatBytes(p.total.toInt())}',
  );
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
                p == null
                    ? tr('Призупинено', 'Paused')
                    : '${tr('Призупинено', 'Paused')} · ${progressText(p)}',
                style: small,
              ),
            ],
          ),
        );
      case PackState.queued:
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(tr('У черзі', 'Queued'), style: small),
        );
      case PackState.failed:
        return Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            manager.error ?? tr('Не вдалося завантажити', 'Download failed'),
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
      PackState.installed => Tooltip(
        message: tr('Встановлено', 'Installed'),
        child: const Padding(
          padding: EdgeInsets.all(8),
          child: Icon(Icons.check_circle),
        ),
      ),
      PackState.downloading => IconButton(
        tooltip: tr(
          'Призупинити (продовжиться з місця зупинки)',
          'Pause (resumes where it stopped)',
        ),
        icon: const Icon(Icons.pause),
        onPressed: manager.pause,
      ),
      PackState.paused || PackState.failed => IconButton(
        tooltip: tr('Продовжити', 'Resume'),
        icon: const Icon(Icons.play_arrow),
        onPressed: () => manager.enqueue([id]),
      ),
      PackState.queued => IconButton(
        tooltip: tr('Прибрати з черги', 'Remove from queue'),
        icon: const Icon(Icons.close),
        onPressed: () => manager.remove(id),
      ),
      // Черга на паузі: нове лише стає в чергу, нічого само не вмикається.
      PackState.update ||
      PackState.available when manager.queuePaused => IconButton(
        tooltip:
            '${tr('Додати до черги', 'Add to queue')} · ${formatBytes(pack.sizeBytes.toInt())}',
        icon: const Icon(Icons.playlist_add),
        onPressed: () => manager.addToQueue([id]),
      ),
      PackState.update => IconButton(
        tooltip:
            '${tr('Оновити', 'Update')} · ${formatBytes(pack.sizeBytes.toInt())}',
        icon: const Icon(Icons.update),
        onPressed: () => manager.enqueue([id]),
      ),
      PackState.available => IconButton(
        tooltip:
            '${tr('Завантажити', 'Download')} · ${formatBytes(pack.sizeBytes.toInt())}',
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
              tr(
                'У каталозі поки немає: ${widget.label}.',
                'Not in the catalogue yet: ${widget.label}.',
              ),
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
            label: Text(
              tr(
                'Додати до черги ${widget.label} · $size',
                'Add ${widget.label} to queue · $size',
              ),
            ),
          ),
          PackState.update => FilledButton.icon(
            onPressed: () => m.enqueue([p.id]),
            icon: const Icon(Icons.update),
            label: Text(
              tr(
                'Оновити ${widget.label} · $size',
                'Update ${widget.label} · $size',
              ),
            ),
          ),
          PackState.available => FilledButton.icon(
            onPressed: () => m.enqueue([p.id]),
            icon: const Icon(Icons.download),
            label: Text(
              tr(
                'Завантажити ${widget.label} · $size',
                'Download ${widget.label} · $size',
              ),
            ),
          ),
          PackState.downloading => OutlinedButton.icon(
            onPressed: m.pause,
            icon: const Icon(Icons.pause),
            label: Text(tr('Призупинити', 'Pause')),
          ),
          PackState.paused || PackState.failed => FilledButton.icon(
            onPressed: () => m.enqueue([p.id]),
            icon: const Icon(Icons.play_arrow),
            label: Text(tr('Продовжити завантаження', 'Resume download')),
          ),
          PackState.queued => OutlinedButton.icon(
            onPressed: () => m.remove(p.id),
            icon: const Icon(Icons.close),
            label: Text(tr('У черзі · прибрати', 'Queued · remove')),
          ),
          PackState.installed => Text(tr('Встановлено', 'Installed')),
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            button,
            PackStatusLine(manager: m, id: p.id),
            if (state == PackState.downloading)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  tr(
                    'Можна перейти на інші вкладки, завантаження триває. '
                        'Якщо зв’язок пропаде, воно продовжиться з місця зупинки.',
                    'You can switch to other tabs, the download continues. '
                        'If the connection drops, it resumes where it stopped.',
                  ),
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
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.cloud_off_outlined, size: 20, color: scheme.error),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                manager.catalogError ?? offlineError,
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          tr(
            'Інтернет потрібен лише раз, щоб завантажити файли. Без нього їх можна '
                'взяти з іншого телефона чи ПК з «Автономією» (вкладка «Обмін») або з флешки '
                '(«Пакети» → «З флешки чи файлу»).',
            'The internet is needed only once to download the files. Without it you can '
                'get them from another phone or PC with Autonomy (“Share” tab) or from a USB stick '
                '(“Downloads” → “From a USB stick or file”).',
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: () => manager.loadCatalog(),
              icon: const Icon(Icons.refresh),
              label: Text(tr('Спробувати ще раз', 'Try again')),
            ),
            OutlinedButton.icon(
              onPressed: () => openReceiveFromOther(context),
              icon: const Icon(Icons.devices),
              label: Text(
                tr('Отримати з іншого пристрою', 'Get from another device'),
              ),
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
            ? tr(
                'Збережено ${formatBytes(saved)} з ${formatBytes(size)}',
                'Saved ${formatBytes(saved)} of ${formatBytes(size)}',
              )
            : tr('Призупинено', 'Paused');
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
                  m.restored
                      ? tr(
                          'Продовжити з місця зупинки',
                          'Resume where it stopped',
                        )
                      : tr('Продовжити', 'Resume'),
                ),
              )
            : OutlinedButton.icon(
                onPressed: m.pause,
                icon: const Icon(Icons.pause),
                label: Text(tr('Пауза', 'Pause')),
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
                                ? tr(
                                    'Завантаження призупинено',
                                    'Download paused',
                                  )
                                : tr('Завантаження', 'Downloading'),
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
                        child: Text(
                          tr('Прибрати з черги', 'Remove from queue'),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(current == null ? id : packTitle(current)),
                const SizedBox(height: 6),
                LinearProgressIndicator(value: fraction),
                const SizedBox(height: 4),
                Text(status, style: t.bodySmall),
                const SizedBox(height: 4),
                // До відкриття каталогу розмірів ще немає: не пишемо «0 Б».
                if (rest > 0 || m.catalogStatus == CatalogStatus.ready)
                  Text(
                    [
                      if (rest > 0)
                        tr('Далі в черзі: $rest', 'Next in queue: $rest'),
                      if (m.catalogStatus == CatalogStatus.ready)
                        tr(
                          'лишилося завантажити ${formatBytes(m.queuedBytes)}',
                          '${formatBytes(m.queuedBytes)} left to download',
                        ),
                    ].join(' · '),
                    style: t.bodySmall,
                  ),
                if (m.error != null) ...[
                  const SizedBox(height: 8),
                  Text(m.error!, style: TextStyle(color: scheme.error)),
                  Text(
                    tr(
                      'Уже завантажене не пропаде: натисніть «Продовжити», коли з’явиться зв’язок.',
                      'What is already downloaded will not be lost: tap “Resume” when you are back online.',
                    ),
                  ),
                ] else if (paused)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      tr(
                        'Нове з каталогу стане в кінець черги й почнеться після «Продовжити».',
                        'New items from the catalogue go to the end of the queue and start after “Resume”.',
                      ),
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
    this.onPicking,
  });

  final DownloadManager manager;
  final DownloadPrefs? prefs;

  /// Сповіщає, коли людина вибирає область (`true`) і коли вже вибрала
  /// (`false`): екран «Вітаємо» показує за цим, на якому вона кроці.
  final ValueChanged<bool>? onPicking;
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

  /// Що востаннє повідомили в [RecommendedSetCard.onPicking].
  bool? _reportedPicking;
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
      tr(
        'Усе потрібне для роботи без інтернету',
        'Everything you need to work offline',
      ),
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
          Text(tr('Відкриваємо каталог…', 'Opening the catalogue…')),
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
    final onlyUpdates =
        todo.isNotEmpty &&
        todo.every((p) => m.stateOf(p.id) == PackState.update);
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
    if (widget.onPicking != null && _reportedPicking != picking) {
      _reportedPicking = picking;
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.onPicking?.call(picking),
      );
    }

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
        secondary: Icon(packIcon(p)),
        title: Text(_label(p)),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                installed
                    ? tr('Встановлено', 'Installed')
                    : formatBytes(p.sizeBytes.toInt()),
                if (m.stateOf(p.id) == PackState.update)
                  tr('є нова версія', 'new version available'),
                if (have > 0)
                  tr(
                    'вже збережено ${formatBytes(have)}',
                    '${formatBytes(have)} already saved',
                  ),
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
            ? tr('підходить для цього пристрою', 'suits this device')
            : tr(
                'на цьому пристрої працюватиме повільно',
                'will be slow on this device',
              ),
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
        Text(
          tr(
            'Почніть з карти своєї області: вона працює без інтернету. '
                'Файли завантажаться по черзі, перерване продовжиться з місця зупинки.',
            'Start with the map of your region: it works offline. Files download '
                'one by one, and an interrupted download resumes where it stopped.',
          ),
        ),
        const SizedBox(height: 12),
        if (picking) ...[
          // Свою область простіше натиснути, ніж згадати її назву. Натискати
          // можна лише області, карти яких є в каталозі.
          Text(
            tr(
              'Натисніть свою область на карті або знайдіть її за назвою.',
              'Tap your region on the map or find it by name.',
            ),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: AspectRatio(
              aspectRatio: 1.45,
              child: UkraineOverviewMap(
                selected: region,
                installed: {
                  for (final p in m.catalog)
                    if (p.kind == 'map' && p.installed && p.region != null)
                      p.region!,
                },
                onTap: (id) {
                  if (regions.any((r) => r.$1 == id)) _setRegion(id);
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _query,
            decoration: InputDecoration(
              labelText: tr('Знайдіть свою область', 'Find your region'),
              hintText: tr('Наприклад, Львівська', 'For example, Lviv'),
              prefixIcon: const Icon(Icons.search),
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          if (found.isEmpty)
            Text(
              tr(
                'Такої області в каталозі немає.',
                'No such region in the catalogue.',
              ),
              style: t.bodyMedium,
            )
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
                    label: ChipText(r.$2),
                    onPressed: () => _setRegion(r.$1),
                  ),
              ],
            ),
          if (region != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () => setState(() => _choosing = false),
                child: Text(tr('Скасувати', 'Cancel')),
              ),
            ),
        ] else ...[
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Ваша область: $regionTitle', 'Your region: $regionTitle'),
                  style: t.titleSmall,
                ),
              ),
              TextButton(
                onPressed: () => setState(() => _choosing = true),
                child: Text(tr('Змінити', 'Change')),
              ),
            ],
          ),
          for (final p in maps) tile(p),
          if (region == 'kyivska')
            Text(
              tr(
                'Місто Київ має окремий файл карти, тож тут дві карти: області й міста.',
                'Kyiv city has its own map file, so there are two maps here: the region and the city.',
              ),
              style: t.bodySmall,
            ),
          if (region == 'kyiv')
            Text(
              tr(
                'Це карта лише міста. Карта Київської області лежить в окремому файлі: '
                    'натисніть «Змінити» й виберіть «Київська», щоб мати обидві.',
                'This is a map of the city only. The Kyiv region map is a separate file: '
                    'tap “Change” and choose “Kyiv region” to have both.',
              ),
              style: t.bodySmall,
            ),
          if (extras.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(tr('Додати ще', 'Add more'), style: t.titleSmall),
            for (final p in extras) tile(p, hint: hint(p)),
          ],
        ],
        const SizedBox(height: 8),
        if (allDone)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.check_circle),
            title: Text(
              tr(
                'Усе рекомендоване вже на пристрої.',
                'Everything recommended is already on the device.',
              ),
            ),
          )
        else if (!picking) ...[
          if (todo.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(tr('Нічого не вибрано', 'Nothing selected')),
            )
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                [
                  if (saved > 0)
                    tr(
                      'Вже збережено ${formatBytes(saved)}',
                      '${formatBytes(saved)} already saved',
                    ),
                  tr(
                    'Ще завантажити ${formatBytes(need)}',
                    '${formatBytes(need)} to download',
                  ),
                  if (free != null && free > 0)
                    tr(
                      'вільно ${formatBytes(free)}',
                      '${formatBytes(free)} free',
                    ),
                ].join(' · '),
                style: t.bodySmall,
              ),
            ),
          if (tooBig)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                tr(
                  'Замало місця: ще завантажити ${formatBytes(need)}, вільно ${formatBytes(free)}. '
                      'Зніміть галочку з чогось великого (наприклад, моделі ШІ).',
                  'Not enough space: ${formatBytes(need)} to download, ${formatBytes(free)} free. '
                      'Untick something large (for example, the AI model).',
                ),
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
            icon: Icon(
              m.queuePaused
                  ? Icons.playlist_add
                  : onlyUpdates
                  ? Icons.update
                  : Icons.download,
            ),
            label: Text(
              [
                m.queuePaused
                    ? tr('Додати до черги', 'Add to queue')
                    : onlyUpdates
                    ? tr('Оновити вибране', 'Update selected')
                    : tr('Завантажити вибране', 'Download selected'),
                if (todo.isNotEmpty) formatBytes(need),
              ].join(' · '),
            ),
          ),
          if (need > 1e9)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                tr(
                  'Великі файли краще качати через Wi‑Fi. Застосунок не закривайте, '
                      'доки йде завантаження.',
                  'Large files are better downloaded over Wi‑Fi. Do not close the app '
                      'while downloading.',
                ),
                style: t.bodySmall,
              ),
            ),
        ],
      ],
    );
  }

  String _label(PackView p) => switch (p.kind) {
    'model' => '${tr('Помічник ШІ', 'AI assistant')}: ${p.title}',
    _ => packTitle(p),
  };
}
