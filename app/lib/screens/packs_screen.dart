export 'package:uautonomy/downloads/download_manager.dart'
    show officialCatalogUrl;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/downloads/download_widgets.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/legal/terms.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/src/rust/api/device.dart';
import 'package:uautonomy/src/rust/api/packs.dart';
import 'package:uautonomy/stats/stats.dart';
import 'package:uautonomy/widgets/brand.dart';

Map<String, String> get _tierTitles => {
  'base': tr('Базовий', 'Basic'),
  'pocket': tr('Кишеньковий', 'Pocket'),
  'family': tr('Сімейний', 'Family'),
  'community': tr('Громадський', 'Community'),
};

/// Пакети: що є на пристрої, «усе потрібне одним натиском», каталог за
/// розділами з кнопкою завантаження в кожного пакета, інші джерела
/// (телефон, ПК, хаб) та імпорт з флешки або файлу.
class PacksScreen extends StatefulWidget {
  const PacksScreen({
    super.key,
    required this.onChanged,
    this.manager,
    this.prefs,
  });

  final VoidCallback onChanged;
  final DownloadManager? manager;
  final DownloadPrefs? prefs;

  @override
  State<PacksScreen> createState() => _PacksScreenState();
}

class _PacksScreenState extends State<PacksScreen> {
  late final DownloadManager _m = widget.manager ?? DownloadManager.instance;
  final _url = TextEditingController();
  List<PackView> _installed = const [];
  HardwareView? _hw;
  RecommendationView? _rec;
  String? _busyId;
  ProgressView? _progress;

  @override
  void initState() {
    super.initState();
    _refresh();
    _m.addListener(_onManager);
    _m.ensureCatalog();
    _refreshRecommendation();
  }

  @override
  void dispose() {
    _m.removeListener(_onManager);
    _url.dispose();
    super.dispose();
  }

  /// Встановлені пакети разом з версіями: після оновлення їх стільки ж,
  /// а версія інша.
  Set<String> _installedKeys = const {};

  static Set<String> _keysOf(List<PackView> l) => {
    for (final p in l) '${p.id}@${p.version}',
  };

  /// Після кожного встановленого пакета оновлюємо список «На пристрої».
  void _onManager() {
    if (!mounted) return;
    final now = installedPacks();
    final keys = _keysOf(now);
    if (!setEquals(keys, _installedKeys)) {
      _installedKeys = keys;
      _installed = now;
      _refreshRecommendation();
    }
    setState(() {});
  }

  void _refresh() => setState(() {
    _installed = installedPacks();
    _installedKeys = _keysOf(_installed);
  });

  /// Рекомендація залежить від вільного місця і від того, які моделі є в
  /// каталозі, тож оновлюємо її після відкриття каталогу й змін пакетів.
  void _refreshRecommendation() {
    recommendation().then((r) {
      if (mounted) setState(() => _rec = r);
    });
    hardwareInfo().then((h) {
      if (mounted) setState(() => _hw = h);
    });
  }

  void _changed() {
    _refresh();
    _m.refreshInstalled();
    _refreshRecommendation();
    widget.onChanged();
  }

  Future<void> _openOther() async {
    final u = _url.text.trim();
    if (u.isEmpty) return;
    await _m.loadCatalog(u);
    if (!mounted) return;
    if (_m.catalogStatus == CatalogStatus.failed) {
      showError(
        context,
        tr(
          'Не вдалося відкрити каталог. ${_m.catalogError}',
          'Could not open the catalogue. ${_m.catalogError}',
        ),
      );
    }
  }

  Future<void> _run(
    String id,
    Stream<ProgressView> stream,
    String okText,
  ) async {
    setState(() {
      _busyId = id;
      _progress = null;
    });
    try {
      await for (final p in stream) {
        if (!mounted) return;
        setState(() => _progress = p);
      }
      track('pack_install', {'pack': id, 'ok': 'yes'});
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(okText)));
      }
      _changed();
    } catch (e) {
      track('pack_install', {'pack': id, 'ok': 'no'});
      if (mounted) showError(context, e);
    } finally {
      if (mounted) {
        setState(() {
          _busyId = null;
          _progress = null;
        });
      }
    }
  }

  Future<void> _importFile() async {
    final res = await FilePicker.pickFiles(
      dialogTitle: tr('Файл пакета (.uapack)', 'Pack file (.uapack)'),
    );
    if (res.isEmpty) return;
    final tmp = '${await appDataDir()}/staging/picked';
    final path = await localPathFor(res.single, tmp);
    await _run(
      'import',
      importPack(path: path),
      tr('Пакет імпортовано', 'Pack imported'),
    );
    if (path.startsWith(tmp)) {
      try {
        await File(path).delete();
      } catch (_) {}
    }
    // iOS і Android дають копію вибраного файлу в тимчасовій теці
    // застосунку: пакет уже імпортовано, тож копію (сотні мегабайтів)
    // прибираємо одразу.
    if (Platform.isIOS || Platform.isAndroid) await clearPickedCopies();
  }

  Future<void> _importFolder() async {
    // ignore: deprecated_member_use
    final dir = await FilePicker.getDirectoryPath(
      dialogTitle: tr(
        'Тека пакета з manifest.json',
        'Pack folder with manifest.json',
      ),
    );
    if (dir == null) return;
    await _run(
      'import',
      importPack(path: dir),
      tr('Пакет імпортовано', 'Pack imported'),
    );
  }

  Future<void> _export(PackView p) async {
    // На Android пишемо в теку застосунку на картці пам'яті (видно через
    // USB-кабель у Android/data/org.uautonomy.app/files); на iPhone у
    // Документи застосунку (видно у «Файли» → «На iPhone» → «Автономія»
    // і через Finder на Mac); на ПК питаємо теку.
    String? dir;
    if (Platform.isAndroid) {
      dir = (await getExternalStorageDirectory())?.path;
    } else if (Platform.isIOS) {
      dir = (await getApplicationDocumentsDirectory()).path;
    } else {
      // ignore: deprecated_member_use
      dir = await FilePicker.getDirectoryPath(
        dialogTitle: tr('Куди зберегти пакет', 'Where to save the pack'),
      );
    }
    if (dir == null) return;
    final out = '$dir/${p.id}.uapack';
    try {
      await exportPack(id: p.id, outPath: out);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('Збережено: $out', 'Saved: $out'))),
        );
      }
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> _remove(PackView p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(tr('Видалити «${p.title}»?', 'Delete “${packTitle(p)}”?')),
        content: Text(
          tr(
            'Звільниться ${formatBytes(p.sizeBytes.toInt())}. Пакет можна буде завантажити знову.',
            'This frees ${formatBytes(p.sizeBytes.toInt())}. You can download the pack again later.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(tr('Скасувати', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: Text(tr('Видалити', 'Delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await removePack(id: p.id);
      _changed();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  /// Технічні дані пристрою: згорнуто внизу, бо для вибору пакетів
  /// досить підказки біля моделі ШІ.
  Widget _deviceCard() {
    final h = _hw;
    final r = _rec;
    return ExpansionTile(
      leading: const Icon(Icons.memory),
      title: Text(tr('Ваш пристрій', 'Your device')),
      subtitle: Text(
        h == null
            ? tr('Перевіряємо…', 'Checking…')
            : tr(
                'Вільно ${(h.freeDiskMb.toInt() / 1024).toStringAsFixed(1)} ГБ',
                '${(h.freeDiskMb.toInt() / 1024).toStringAsFixed(1)} GB free',
              ),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (h == null)
          const LinearProgressIndicator()
        else
          Text(
            tr(
              'ОЗП ${(h.totalRamMb.toInt() / 1024).toStringAsFixed(1)} ГБ · '
                  '${h.cpuCores} ядер · вільно ${(h.freeDiskMb.toInt() / 1024).toStringAsFixed(1)} ГБ',
              'RAM ${(h.totalRamMb.toInt() / 1024).toStringAsFixed(1)} GB · '
                  '${h.cpuCores} cores · ${(h.freeDiskMb.toInt() / 1024).toStringAsFixed(1)} GB free',
            ),
          ),
        if (r != null) ...[
          const SizedBox(height: 8),
          Text(recommendationText(r.reason)),
          Text(
            tr(
              'Рекомендований набір: ${_tierTitles[r.packTier] ?? r.packTier}',
              'Recommended set: ${_tierTitles[r.packTier] ?? r.packTier}',
            ),
          ),
        ],
      ],
    );
  }

  Widget _catalogTile(PackView p) {
    final isRecommended =
        p.kind == 'model' &&
        p.modelId != null &&
        p.modelId == (_rec?.modelId ?? _m.recommendedModelId);
    final rec = _rec;
    final tooBig =
        p.kind == 'model' &&
        rec != null &&
        p.modelId != null &&
        !rec.runnableModels.contains(p.modelId);
    return ListTile(
      leading: Icon(packIcon(p)),
      title: Text(packTitle(p)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            [
              formatBytes(p.sizeBytes.toInt()),
              if (isRecommended)
                tr(
                  'рекомендовано для цього пристрою',
                  'recommended for this device',
                ),
              if (tooBig)
                tr(
                  'не для цього пристрою: замало пам’яті чи місця',
                  'not for this device: too little memory or space',
                ),
              if (_m.stateOf(p.id) == PackState.update)
                tr('є нова версія', 'new version available'),
            ].join(' · '),
          ),
          if (plainDescription(packDescription(p)) case final d
              when d.isNotEmpty)
            Text(d),
          PackStatusLine(manager: _m, id: p.id),
        ],
      ),
      trailing: PackActionIcon(manager: _m, pack: p),
    );
  }

  Widget _installedTile(PackView p) => ListTile(
    leading: Icon(packIcon(p)),
    title: Text(packTitle(p)),
    // Рівень пакета («Сімейний», «Кишеньковий») — внутрішній поділ каталогу;
    // біля встановленої карти чи моделі він людині нічого не каже.
    subtitle: Text(
      [
        formatBytes(p.sizeBytes.toInt()),
        // У моделей версія — це хеш файлу: людині він нічого не каже.
        if (!RegExp(r'^[0-9a-f]{8,}$').hasMatch(p.version)) 'v${p.version}',
      ].join(' · '),
    ),
    trailing: PopupMenuButton<String>(
      onSelected: (v) => v == 'export' ? _export(p) : _remove(p),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'export',
          child: Text(
            tr('Зберегти у файл (.uapack)', 'Save to file (.uapack)'),
          ),
        ),
        PopupMenuItem(value: 'remove', child: Text(tr('Видалити', 'Delete'))),
      ],
    ),
  );

  /// Каталог за розділами: помічник ШІ (рекомендована модель першою),
  /// довідники, карти (27 областей згорнуто, щоб не ховали решту).
  List<Widget> _catalogSections(TextTheme t) {
    final rec = _rec?.modelId ?? _m.recommendedModelId;
    final models = _m.catalog.where((p) => p.kind == 'model').toList()
      ..sort((a, b) {
        int r(PackView p) => p.modelId == rec ? 0 : 1;
        return r(a).compareTo(r(b));
      });
    final content = _m.catalog.where((p) => p.kind == 'content').toList();
    final maps = _m.catalog.where((p) => p.kind == 'map').toList()
      ..sort(DownloadManager.compareRegions);
    final other = _m.catalog
        .where((p) => !const {'model', 'content', 'map'}.contains(p.kind))
        .toList();
    Widget heading(String s) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Text(s, style: t.titleSmall),
    );
    final mapsInstalled = maps
        .where((p) => _m.stateOf(p.id) == PackState.installed)
        .length;
    return [
      if (models.isNotEmpty) ...[
        heading(tr('Помічник ШІ', 'AI assistant')),
        for (final p in models) _catalogTile(p),
      ],
      if (content.isNotEmpty) ...[
        heading(
          tr('Довідники й енциклопедії', 'Reference books and encyclopedias'),
        ),
        for (final p in content) _catalogTile(p),
      ],
      if (maps.isNotEmpty)
        ExpansionTile(
          leading: const Icon(Icons.map),
          title: Text(
            tr(
              'Карти областей (${maps.length})',
              'Regional maps (${maps.length})',
            ),
          ),
          subtitle: Text(
            mapsInstalled == 0
                ? tr('Натисніть, щоб вибрати область', 'Tap to choose a region')
                : tr(
                    'Встановлено: $mapsInstalled',
                    'Installed: $mapsInstalled',
                  ),
          ),
          children: [for (final p in maps) _catalogTile(p)],
        ),
      for (final p in other) _catalogTile(p),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final importing = _busyId == 'import';
    final fraction = progressFraction(_progress);
    // Порядок: що качається зараз, що вже є, що можна додати, і наприкінці
    // згорнуті технічні дані. На широкому вікні наявне ліворуч, а нове
    // праворуч: інакше каталог ховався під згином вузької колонки.
    final onDevice = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(tr('На пристрої', 'On this device'), style: t.titleMedium),
      ),
      if (_installed.isEmpty)
        ListTile(
          leading: const Icon(Icons.offline_pin_outlined),
          title: Text(tr('Термінові картки', 'Emergency cards')),
          subtitle: Text(
            tr(
              'Вбудовані в застосунок і працюють без інтернету',
              'Built into the app and work offline',
            ),
          ),
        ),
      for (final p in _installed) _installedTile(p),
      if (importing) ...[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LinearProgressIndicator(value: fraction),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          child: Text(progressText(_progress)),
        ),
      ],
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _busyId != null || _m.busy ? null : _importFile,
              icon: const Icon(Icons.usb),
              label: Text(tr('З флешки чи файлу', 'From a USB stick or file')),
            ),
            // Теку на телефоні не вибрати: Android і iOS дають доступ
            // лише до окремих файлів.
            if (!Platform.isAndroid && !Platform.isIOS)
              OutlinedButton.icon(
                onPressed: _busyId != null || _m.busy ? null : _importFolder,
                icon: const Icon(Icons.folder_open),
                label: Text(tr('З теки', 'From a folder')),
              ),
          ],
        ),
      ),
    ];
    final toAdd = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Text(
          tr('Додати матеріали', 'Add materials'),
          style: t.titleMedium,
        ),
      ),
      if (_m.isOfficial) RecommendedSetCard(manager: _m, prefs: widget.prefs),
      // Без зв'язку картка набору вище вже пояснює, що робити; другий
      // такий самий блок під «Усі пакети» лише дублював би його.
      if (!(_m.isOfficial && _m.catalogStatus == CatalogStatus.failed))
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            _m.isOfficial
                ? tr('Усі пакети', 'All packs')
                : tr('Пакети з іншого пристрою', 'Packs from another device'),
            style: t.titleSmall,
          ),
        ),
      if (_m.catalogStatus == CatalogStatus.loading)
        const Padding(
          padding: EdgeInsets.all(16),
          child: LinearProgressIndicator(),
        ),
      if (_m.catalogStatus == CatalogStatus.failed && !_m.isOfficial)
        Padding(
          padding: const EdgeInsets.all(16),
          child: CatalogProblem(manager: _m),
        ),
      if (_m.catalogStatus == CatalogStatus.ready)
        ListTile(
          leading: const Icon(Icons.verified_user),
          title: Text(
            _m.catalogUrl.toLowerCase().startsWith('https://')
                ? tr(
                    'Каталог справжній: перевірено, що він від «Автономії».',
                    'The catalogue is genuine: verified to come from Autonomy.',
                  )
                : tr(
                    'Каталог з іншого пристрою. Перед встановленням застосунок перевірить підпис кожного пакета.',
                    'Catalogue from another device. The app will check the signature of each pack before installing it.',
                  ),
          ),
        ),
      ..._catalogSections(t),
    ];
    final other = <Widget>[
      ExpansionTile(
        leading: const Icon(Icons.devices),
        title: Text(
          tr('З іншого телефона, ПК чи хаба', 'From another phone, PC or hub'),
        ),
        subtitle: Text(
          tr(
            'Коли інтернету немає, а поруч є «Автономія»',
            'When there is no internet but Autonomy is nearby',
          ),
        ),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          Text(
            tr(
              'Адресу іншого телефона чи ПК з «Автономією» видно на його вкладці «Обмін» (там є QR-код).',
              'The address of another phone or PC with Autonomy is shown on its “Share” tab (next to the QR code).',
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _url,
                  keyboardType: TextInputType.url,
                  decoration: InputDecoration(
                    labelText: tr('Адреса пристрою', 'Device address'),
                    hintText: 'http://192.168.43.1:8642',
                    border: OutlineInputBorder(),
                  ),
                  onSubmitted: (_) => _openOther(),
                ),
              ),
              const SizedBox(width: 8),
              _m.catalogStatus == CatalogStatus.loading
                  ? const CircularProgressIndicator()
                  : IconButton.filled(
                      tooltip: tr('Відкрити каталог', 'Open catalogue'),
                      icon: const Icon(Icons.arrow_forward),
                      onPressed: _m.busy ? null : _openOther,
                    ),
            ],
          ),
          if (!_m.isOfficial) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: _m.busy
                    ? null
                    : () => _m.loadCatalog(officialCatalogUrl),
                child: Text(
                  tr(
                    'Повернутися до офіційного каталогу',
                    'Back to the official catalogue',
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
      _deviceCard(),
      ListTile(
        leading: const Icon(Icons.gavel),
        title: Text(tr('Умови використання', 'Terms of use')),
        subtitle: Text(
          tr(
            'Обмеження для моделей ШІ, медичне застереження, ліцензії',
            'AI model restrictions, medical disclaimer, licences',
          ),
        ),
        trailing: const RowChevron(),
        onTap: () => Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const TermsScreen())),
      ),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 960;
        return ContentWidth(
          maxWidth: wide ? 1160 : 760,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: [
              TabHeader(title: tr('Пакети', 'Downloads')),
              DownloadQueueCard(manager: _m),
              if (wide)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: _column([...onDevice, const Divider(), ...other]),
                    ),
                    const SizedBox(width: 16),
                    Expanded(flex: 6, child: _column(toAdd)),
                  ],
                )
              else ...[
                ...onDevice,
                const Divider(),
                ...toAdd,
                const Divider(),
                ...other,
              ],
            ],
          ),
        );
      },
    );
  }

  static Widget _column(List<Widget> children) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );
}

/// Опис пакета без технічних хвостів каталогу: «(unsloth/…-GGUF)»,
/// «(wikipedia_uk_….zim)». Людині вони нічого не кажуть.
String plainDescription(String s) =>
    s.replaceAll(RegExp(r'\s*\([^()]*(?:/|\.zim|GGUF)[^()]*\)'), '').trim();
