import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/ai/ai_service.dart';
import 'package:uautonomy/ai/report.dart';
import 'package:uautonomy/downloads/download_manager.dart';
import 'package:uautonomy/downloads/download_widgets.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/legal/terms.dart';
import 'package:uautonomy/screens/common.dart';
import 'package:uautonomy/screens/library_screen.dart';
import 'package:uautonomy/screens/reference_search.dart';
import 'package:uautonomy/src/rust/api/ai.dart';
import 'package:uautonomy/src/rust/api/device.dart';
import 'package:uautonomy/src/rust/api/library.dart';
import 'package:uautonomy/stats/ai_stats.dart';
import 'package:uautonomy/theme.dart';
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

  /// Запитання, на яке відповіді ще немає: видно на екрані, поки модель
  /// завантажується (на телефоні це близько пів хвилини).
  String? _waiting;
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
        tr(
          'Завантажено за ${(_ai.lastLoadTime!.inMilliseconds / 1000).toStringAsFixed(1)} с',
          'Loaded in ${(_ai.lastLoadTime!.inMilliseconds / 1000).toStringAsFixed(1)} s',
        ),
        // Модель відображена в пам'ять (mmap): Android рахує її сторінки як
        // кеш, тож «зайняло» буває ≈0.0 ГБ. Таке число лише плутає.
        if (used >= 100)
          tr(
            'зайняло ≈${(used / 1024).toStringAsFixed(1)} ГБ ОЗП',
            'uses ≈${(used / 1024).toStringAsFixed(1)} GB RAM',
          ),
        tr(
          'вільно ${(after.availableMb.toInt() / 1024).toStringAsFixed(1)} ГБ',
          '${(after.availableMb.toInt() / 1024).toStringAsFixed(1)} GB free',
        ),
        if (backend != null)
          layers == null || layers <= 0
              ? tr('працює на: $backend (процесор)', 'runs on: $backend (CPU)')
              : tr(
                  'працює на: $backend, $layers шарів на відеокарті',
                  'runs on: $backend, $layers layers on the GPU',
                ),
        if (_ai.gpuError != null)
          '${tr('відеокарта недоступна', 'GPU unavailable')}: ${_ai.gpuError!.length > 160 ? '${_ai.gpuError!.substring(0, 160)}…' : _ai.gpuError}',
      ].join(' · ');
      return true;
    } catch (e) {
      if (mounted) {
        showError(
          context,
          tr(
            'Не вдалося запустити модель. ${errorText(e)}',
            'Could not start the model. ${errorText(e)}',
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _importModel() async {
    final res = await FilePicker.pickFiles(
      dialogTitle: tr('Файл моделі (.gguf)', 'Model file (.gguf)'),
    );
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
    setState(() {
      _busy = true;
      _waiting = q;
    });
    final sel = _selected;
    if (!_ai.isLoaded && sel != null && askRoute(question: q).mode != 'cards') {
      if (!await _load(sel)) {
        if (mounted) {
          _input.text = q;
          setState(() {
            _busy = false;
            _waiting = null;
          });
        }
        return;
      }
      // Поки модель завантажувалась, людина натиснула «Зупинити».
      if (!mounted || _waiting != q) return;
    }
    _ai.ask(q).listen((a) {
      if (!mounted) return;
      setState(() {
        _waiting = null;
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
            tr(
              'Остання відповідь: перше слово за '
                  '${(last.first.firstTokenMs! / 1000).toStringAsFixed(1)} с',
              'Last answer: first word after '
                  '${(last.first.firstTokenMs! / 1000).toStringAsFixed(1)} s',
            ),
            if (last.first.tokensPerSecond != null)
              '≈${last.first.tokensPerSecond!.toStringAsFixed(1)} ${tr('токен/с', 'tokens/s')}',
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
              Text(
                tr('Модель і діагностика', 'Model and diagnostics'),
                style: t.titleLarge,
              ),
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
                title: Text(
                  tr(
                    'Додати свою модель з файлу',
                    'Add your own model from a file',
                  ),
                ),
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
                title: Text(tr('Умови використання', 'Terms of use')),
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
    final b = BrandColors.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          tr(
            'Термінові картки й пошук працюють і без моделі ШІ.',
            'Emergency cards and search work without an AI model.',
          ),
          style: t.bodyMedium,
        ),
        const SizedBox(height: 12),
        const ReferenceSearch(),
        const SizedBox(height: 24),
        // Одна головна дія: завантажити рекомендовану модель. Інші способи
        // (інша модель, свій файл) сховані за одним тихим посиланням, щоб не
        // змагатися з нею за увагу.
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: b.tint,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(Icons.auto_awesome, color: b.blue, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        tr(
                          'Відповіді своїми словами',
                          'Answers in plain words',
                        ),
                        style: t.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    'Помічник ШІ відповідає на запитання з опорою на довідку. '
                        'Працює на пристрої, без інтернету.',
                    'The AI assistant answers questions based on the guide. '
                        'It runs on the device, offline, and answers only in '
                        'Ukrainian.',
                  ),
                ),
                const SizedBox(height: 14),
                // Якщо жодна модель не потягне на цьому пристрої (2–3 ГБ ОЗП),
                // кнопки немає: інакше вона просила б інтернет, щоб завантажити
                // те, що все одно не запуститься.
                if (rec == null || rec.modelId != null)
                  PackDownloadPanel(
                    manager: DownloadManager.instance,
                    find: (m) =>
                        m.modelPack(rec?.modelId) ??
                        m.modelPack(m.recommendedModelId),
                    label: tr('помічника ШІ', 'the AI assistant'),
                  ),
                if (rec != null) ...[
                  const SizedBox(height: 8),
                  Text(recommendationText(rec.reason), style: t.bodySmall),
                ],
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _otherWays,
                    child: Text(
                      tr(
                        'Інші способи додати модель',
                        'Other ways to add a model',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Інша модель з каталогу або свій файл: для тих, хто знає, чого хоче.
  void _otherWays() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.list_alt),
              title: Text(
                tr('Інші моделі в «Пакетах»', 'Other models in “Downloads”'),
              ),
              onTap: () {
                Navigator.of(sheet).pop();
                widget.onOpenPacks();
              },
            ),
            ListTile(
              leading: const Icon(Icons.upload_file),
              title: Text(tr('Вибрати файл моделі', 'Choose a model file')),
              subtitle: Text(
                tr(
                  'Файл GGUF з флешки або з диска.',
                  'A GGUF file from a USB stick or a disk.',
                ),
              ),
              onTap: () {
                Navigator.of(sheet).pop();
                _importModel();
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ContentWidth(
      child: Column(
        children: [
          TabHeader(
            title: tr('Помічник', 'Assistant'),
            trailing: [
              if (_models.isNotEmpty)
                IconButton(
                  tooltip: tr('Модель і діагностика', 'Model and diagnostics'),
                  icon: const Icon(Icons.tune),
                  onPressed: _showModelSheet,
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
    final big = MediaQuery.textScalerOf(context).scale(16) > 20;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Text(
            // Із великим шрифтом повне застереження забирало б місце у
            // відповіді, тож у розмові воно коротше.
            big && _answers.isNotEmpty
                ? tr(
                    'ШІ може помилятися, звіряйте з джерелом. У небезпеці: 112.',
                    'AI can be wrong, check the source. In danger: 112.',
                  )
                : tr(
                    'Відповіді ШІ можуть містити помилки. Завжди перевіряйте за джерелом. $emergencyNote',
                    'The assistant answers only in Ukrainian; questions in English get '
                        'matching cards. AI answers can contain mistakes, always check '
                        'the source. $emergencyNote',
                  ),
            style: const TextStyle(fontSize: 12.5, height: 1.35),
          ),
        ),
        if (_loading) ...[
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              tr('Готуємо модель…', 'Preparing the model…'),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
        Expanded(
          child: _answers.isEmpty && _waiting == null && !_loading
              ? _Examples(
                  onAsk: (q) {
                    _input.text = q;
                    _send();
                  },
                )
              : ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: _answers.length + (_waiting == null ? 0 : 1),
                  itemBuilder: (context, i) {
                    final waiting = _waiting;
                    if (waiting == null) {
                      return _AnswerTile(answer: _answers[i]);
                    }
                    return i == 0
                        ? _WaitingTile(question: waiting)
                        : _AnswerTile(answer: _answers[i - 1]);
                  },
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
                    hintText: big
                        ? tr('Запитання', 'Question')
                        : _ai.isLoaded || _selected != null
                        ? tr(
                            'Запитайте, наприклад: як очистити воду?',
                            'Ask, for example: how to purify water?',
                          )
                        : tr(
                            'Медичні картки знайдуться і без моделі',
                            'Medical cards are found even without a model',
                          ),
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _busy
                  ? IconButton.filledTonal(
                      tooltip: tr('Зупинити', 'Stop'),
                      icon: const Icon(Icons.stop),
                      onPressed: () async {
                        final waiting = _waiting;
                        setState(() {
                          _busy = false;
                          _waiting = null;
                          if (waiting != null) _input.text = waiting;
                        });
                        await _ai.stop();
                      },
                    )
                  : IconButton.filled(
                      tooltip: tr('Надіслати', 'Send'),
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

/// Запитання людини праворуч, як у месенджері.
class _QuestionBubble extends StatelessWidget {
  const _QuestionBubble(this.question);

  final String question;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(question),
    ),
  );
}

/// Порожня розмова: приклади запитань замість голого екрана.
class _Examples extends StatelessWidget {
  const _Examples({required this.onAsk});

  final ValueChanged<String> onAsk;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          Text(
            tr('Про що запитати', 'What you can ask'),
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final q in [
                tr('Як знезаразити воду?', 'How to disinfect water?'),
                tr(
                  'Що покласти в тривожний рюкзак?',
                  'What to pack in a go-bag?',
                ),
                tr(
                  'Як зберегти тепло без опалення?',
                  'How to keep warm without heating?',
                ),
              ])
                ActionChip(label: ChipText(q), onPressed: () => onAsk(q)),
            ],
          ),
        ],
      ),
    ),
  );
}

class _WaitingTile extends StatelessWidget {
  const _WaitingTile({required this.question});

  final String question;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _QuestionBubble(question),
        const SizedBox(height: 8),
        const Align(
          alignment: Alignment.centerLeft,
          child: CircularProgressIndicator(),
        ),
      ],
    ),
  );
}

/// Джерело під відповіддю. Не чип: чип обрізав довгий підпис саме на
/// позначці «не перевірено», тож вона стоїть окремим рядком.
class SourceTile extends StatelessWidget {
  const SourceTile({
    super.key,
    required this.number,
    required this.title,
    required this.reviewed,
    required this.onTap,
  });

  final int number;
  final String title;
  final bool reviewed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final b = BrandColors.of(context);
    return Material(
      color: b.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: b.line),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                Text(
                  '$number',
                  style: t.bodyMedium?.copyWith(
                    color: b.blue,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: t.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (!reviewed)
                        Text(
                          tr('не перевірено', 'not checked'),
                          style: t.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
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
          _QuestionBubble(answer.question),
          const SizedBox(height: 8),
          if (answer.route != null)
            RoutedAnswer(route: answer.route!)
          else if (answer.error != null)
            Text(
              tr(
                'Помилка: ${answer.error}',
                answer.error == 'Модель не завантажено'
                    ? 'Error: the model is not loaded'
                    : 'Error: ${answer.error}',
              ),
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
            for (final s in answer.shownSources)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: SourceTile(
                  number: s.number,
                  title: s.title,
                  reviewed: s.reviewed,
                  onTap: () => _openSource(context, s.key),
                ),
              ),
          ] else if (answer.done && answer.route == null)
            Text(
              answer.sources.isEmpty
                  ? tr(
                      'У бібліотеці не знайдено джерел за цим запитанням.',
                      'No sources for this question were found in the library.',
                    )
                  : tr(
                      'Відповідь не спирається на жодне джерело з бібліотеки.',
                      'The answer does not rely on any source from the library.',
                    ),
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
                label: Text(
                  tr('Поскаржитися на відповідь', 'Report this answer'),
                ),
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
