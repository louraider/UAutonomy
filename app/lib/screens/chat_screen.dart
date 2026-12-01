import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/ai/ai_service.dart';
import 'package:uautonomy/ai/report.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/downloads/download_widgets.dart';
import 'package:uautonomy/legal/terms.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/screens/reference_search.dart';
import 'package:uautonomy/src/rust/api/ai.dart';
import 'package:uautonomy/src/rust/api/device.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/stats/ai_stats.dart';
import 'package:uautonomy/widgets/brand.dart';
import 'package:uautonomy/widgets/markdown_view.dart';

/// Помічник: локальна модель відповідає з опорою на бібліотеку.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.version,
    required this.onOpenPacks,
  });

  final ValueListenable<int> version;
  final VoidCallback onOpenPacks;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _ai = AiService();
  final _input = TextEditingController();
  final _answers = <AiAnswer>[];
  List<LocalModel> _models = const [];

  /// Вибрана модель. Вибирається сама (рекомендована або єдина), а в
  /// пам'ять завантажується при першому запитанні, щоб не забирати ОЗП,
  /// поки помічником не користуються.
  LocalModel? _selected;
  RecommendationView? _rec;
  bool _loading = false;
  bool _busy = false;
  String? _diag;

  @override
  void initState() {
    super.initState();
    widget.version.addListener(_refresh);
    _refresh();
    recommendation().then((r) {
      if (mounted) {
        setState(() => _rec = r);
        _autoSelect();
      }
    });
  }

  @override
  void dispose() {
    widget.version.removeListener(_refresh);
    _ai.unload();
    _input.dispose();
    super.dispose();
  }

  void _refresh() {
    setState(() => _models = localModels());
    _autoSelect();
    recommendation().then((r) {
      if (mounted) setState(() => _rec = r);
    });
  }

  void _autoSelect() {
    final sel = _selected;
    if (sel != null && _models.any((m) => m.path == sel.path)) return;
    if (_models.isEmpty) {
      setState(() => _selected = null);
      return;
    }
    final rec = _rec?.modelId;
    setState(
      () => _selected =
          _models.where((m) => m.id == rec).firstOrNull ?? _models.first,
    );
  }

  /// Завантажує модель у пам'ять. Перед першим використанням ШІ просить
  /// погодитися з умовами; false, якщо користувач відмовився чи сталася помилка.
  Future<bool> _load(LocalModel m) async {
    if (!await ensureTermsAccepted(context)) return false;
    if (!mounted) return false;
    setState(() => _loading = true);
    try {
      _selected = m;
      final before = await ramStatus();
      await _ai.load(m);
      final after = await ramStatus();
      final used = before.availableMb.toInt() - after.availableMb.toInt();
      final backend = _ai.backendName;
      final layers = _ai.gpuLayers;
      _diag = [
        'Завантажено за ${(_ai.lastLoadTime!.inMilliseconds / 1000).toStringAsFixed(1)} с',
        // Модель відображена в пам'ять (mmap): Android рахує її сторінки як
        // кеш, тож «зайняло» буває ≈0.0 ГБ. Таке число лише плутає.
        if (used >= 100) 'зайняло ≈${(used / 1024).toStringAsFixed(1)} ГБ ОЗП',
        'вільно ${(after.availableMb.toInt() / 1024).toStringAsFixed(1)} ГБ',
        if (backend != null)
          layers == null || layers <= 0
              ? 'працює на: $backend (процесор)'
              : 'працює на: $backend, $layers шарів на відеокарті',
        if (_ai.gpuError != null)
          'відеокарта недоступна: ${_ai.gpuError!.length > 160 ? '${_ai.gpuError!.substring(0, 160)}…' : _ai.gpuError}',
      ].join(' · ');
      return true;
    } catch (e) {
      if (mounted) {
        showError(context, 'Не вдалося запустити модель. ${errorText(e)}');
      }
      return false;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _importModel() async {
    final res = await FilePicker.pickFiles(dialogTitle: 'Файл моделі (.gguf)');
    if (res.isEmpty) return;
    setState(() => _loading = true);
    try {
      // Великий файл копіюємо одразу в теку моделей, без проміжної копії.
      final dir = '${await appDataDir()}/models';
      final path = await moveFromPickerCache(
        await localPathFor(res.single, dir),
        dir,
      );
      final m = await importModelFile(path: path);
      // На iOS і Android вибраний файл спершу копіюється в тимчасову теку:
      // модель уже в теці моделей, тож гігабайтну копію прибираємо.
      if (Platform.isIOS || Platform.isAndroid) await clearPickedCopies();
      _refresh();
      await _load(m);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  final _tracked = Set<AiAnswer>.identity();

  Future<void> _send() async {
    final q = _input.text.trim();
    if (q.isEmpty || _busy) return;
    _input.clear();
    setState(() => _busy = true);
    final sel = _selected;
    if (!_ai.isLoaded && sel != null && askRoute(question: q).mode != 'cards') {
      if (!await _load(sel)) {
        if (mounted) {
          _input.text = q;
          setState(() => _busy = false);
        }
        return;
      }
    }
    _ai.ask(q).listen((a) {
      if (!mounted) return;
      setState(() {
        if (!_answers.contains(a)) _answers.insert(0, a);
        if (a.done) _busy = false;
      });
      if (a.done && _tracked.add(a)) trackAnswer(a);
    });
  }

  /// Модель, умови й технічні дані в окремій панелі: у розмові їм не
  /// місце, особливо на телефоні з відкритою клавіатурою.
  Future<void> _showModelSheet() async {
    final current = (_ai.model ?? _selected)?.path;
    final last = _answers.where((a) => a.done && a.firstTokenMs != null);
    final speed = last.isEmpty
        ? null
        : [
            'Остання відповідь: перше слово за '
                '${(last.first.firstTokenMs! / 1000).toStringAsFixed(1)} с',
            if (last.first.tokensPerSecond != null)
              '≈${last.first.tokensPerSecond!.toStringAsFixed(1)} токен/с',
          ].join(' · ');
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        final t = Theme.of(ctx).textTheme;
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            children: [
              Text('Модель і діагностика', style: t.titleLarge),
              const SizedBox(height: 8),
              for (final m in _models)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    m.path == current
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  // Довга назва файлу на вузькому екрані налазила б на розмір.
                  title: Text(
                    m.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(formatBytes(m.sizeBytes.toInt())),
                  onTap: _loading || m.path == current
                      ? null
                      : () {
                          Navigator.of(ctx).pop();
                          _load(m);
                        },
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.upload_file),
                title: const Text('Додати свою модель з файлу'),
                onTap: _loading
                    ? null
                    : () {
                        Navigator.of(ctx).pop();
                        _importModel();
                      },
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.gavel),
                title: const Text('Умови використання'),
                onTap: () {
                  Navigator.of(ctx).pop();
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TermsScreen(),
                    ),
                  );
                },
              ),
              if (_diag != null || speed != null) ...[
                const Divider(),
                if (_diag != null) Text(_diag!, style: t.bodySmall),
                if (speed != null) ...[
                  const SizedBox(height: 4),
                  Text(speed, style: t.bodySmall),
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  /// Без моделі вкладка не порожня: пошук у довідці працює локально, а
  /// модель для відповідей своїми словами можна додати нижче.
  Widget _noModel() {
    final rec = _rec;
    final t = Theme.of(context).textTheme;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Термінові картки й пошук працюють і без моделі ШІ.',
          style: t.bodyMedium,
        ),
        const SizedBox(height: 12),
        const ReferenceSearch(),
        const SizedBox(height: 24),
        const Divider(),
        const SizedBox(height: 8),
        Text('Додати відповіді ШІ', style: t.titleMedium),
        const SizedBox(height: 4),
        const Text(
          'Модель відповідає своїми словами з опорою на довідку. '
          'Працює на пристрої, без інтернету.',
        ),
        if (rec != null) ...[
          const SizedBox(height: 4),
          Text(rec.reason, style: t.bodySmall),
        ],
        const SizedBox(height: 12),
        // Модель завантажується тут же, одним натиском, без пошуку в каталозі.
        // Якщо жодна модель не потягне на цьому пристрої (2–3 ГБ ОЗП), панель
        // не показуємо: інакше там писало «У каталозі поки немає: модель»
        // чи просило інтернет, щоб завантажити те, що все одно не запуститься.
        if (rec == null || rec.modelId != null)
          PackDownloadPanel(
            manager: DownloadManager.instance,
            find: (m) =>
                m.modelPack(rec?.modelId) ?? m.modelPack(m.recommendedModelId),
            label: 'модель',
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton(
              onPressed: widget.onOpenPacks,
              child: const Text('Інші моделі в «Пакетах»'),
            ),
            OutlinedButton.icon(
              onPressed: _importModel,
              icon: const Icon(Icons.upload_file),
              label: const Text('Вибрати файл моделі'),
            ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return ContentWidth(
      child: Column(
        children: [
          TabHeader(
            title: 'Помічник',
            trailing: [
              if (_models.isNotEmpty)
                IconButton(
                  tooltip: 'Модель і діагностика',
                  icon: const Icon(Icons.tune),
                  onPressed: _showModelSheet,
                )
              else
                IconButton(
                  tooltip: 'Умови використання',
                  icon: const Icon(Icons.gavel),
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const TermsScreen(),
                    ),
                  ),
                ),
            ],
          ),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    if (_models.isEmpty) return _noModel();
    return Column(
      children: [
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            'Відповіді ШІ можуть містити помилки. Завжди перевіряйте за джерелом. $emergencyNote',
            style: TextStyle(fontSize: 12.5, height: 1.35),
          ),
        ),
        if (_loading) ...[
          const LinearProgressIndicator(),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text('Готуємо модель…', style: TextStyle(fontSize: 12.5)),
          ),
        ],
        Expanded(
          child: ListView.builder(
            reverse: true,
            padding: const EdgeInsets.all(12),
            itemCount: _answers.length,
            itemBuilder: (context, i) => _AnswerTile(answer: _answers[i]),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  enabled: !_loading,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: _ai.isLoaded || _selected != null
                        ? 'Запитайте, наприклад: як очистити воду?'
                        : 'Медичні картки знайдуться і без моделі',
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _busy
                  ? IconButton.filledTonal(
                      tooltip: 'Зупинити',
                      icon: const Icon(Icons.stop),
                      onPressed: () async {
                        await _ai.stop();
                        setState(() => _busy = false);
                      },
                    )
                  : IconButton.filled(
                      tooltip: 'Надіслати',
                      icon: const Icon(Icons.send),
                      onPressed: _loading ? null : _send,
                    ),
            ],
          ),
        ),
      ],
    );
  }
}

class _AnswerTile extends StatelessWidget {
  const _AnswerTile({required this.answer});

  final AiAnswer answer;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(answer.question),
            ),
          ),
          const SizedBox(height: 8),
          if (answer.route != null)
            RoutedAnswer(route: answer.route!)
          else if (answer.error != null)
            Text(
              'Помилка: ${answer.error}',
              style: TextStyle(color: scheme.error),
            )
          else if (answer.text.isEmpty && !answer.done)
            const Align(
              alignment: Alignment.centerLeft,
              child: CircularProgressIndicator(),
            )
          else
            MarkdownView(data: cleanAiText(answer.text.toString())),
          if (answer.shownSources.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final s in answer.shownSources)
                  ActionChip(
                    avatar: Text('${s.number}'),
                    label: Text(
                      s.reviewed ? s.title : '${s.title} · не перевірено',
                      overflow: TextOverflow.ellipsis,
                    ),
                    onPressed: () => _openSource(context, s.key),
                  ),
              ],
            ),
          ] else if (answer.done && answer.route == null)
            Text(
              answer.sources.isEmpty
                  ? 'У бібліотеці не знайдено джерел за цим запитанням.'
                  : 'Відповідь не спирається на жодне джерело з бібліотеки.',
              style: t.bodySmall,
            ),
          if (answer.done &&
              answer.error == null &&
              answer.route == null &&
              answer.text.isNotEmpty)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => showReportSheet(
                  context,
                  question: answer.question,
                  answer: cleanAiText(answer.text.toString()),
                ),
                icon: const Icon(Icons.flag_outlined, size: 18),
                label: const Text('Поскаржитися на відповідь'),
              ),
            ),
        ],
      ),
    );
  }

  void _openSource(BuildContext context, String key) {
    if (key.startsWith('card:')) {
      final c = card(id: key.substring(5));
      if (c != null) openCard(context, c);
    } else {
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => DocScreen(docKey: key)));
    }
  }
}
