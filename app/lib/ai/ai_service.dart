import 'dart:async';
import 'dart:io';

import 'package:llamadart/llamadart.dart';
import 'package:uautonomy/l10n.dart';
import 'package:uautonomy/src/rust/api/ai.dart';
import 'package:uautonomy/src/rust/api/device.dart';
import 'package:uautonomy/src/rust/api/library.dart' as libapi;

/// Запитання без жодної кирилиці, але з латинськими літерами: англійською
/// або українською в англійській розкладці («rhjdjntxf»).
bool isLatinQuestion(String q) =>
    !RegExp(r'[\u0400-\u04FF]').hasMatch(q) && RegExp(r'[A-Za-z]').hasMatch(q);

/// Відповідь на запитання латиницею: лише картки з пошуку (пошук знає
/// англійські назви й теги карток і виправляє розкладку), без моделі.
RouteView latinRoute(
  String question,
  List<libapi.HitView> Function({required String query}) search,
) {
  final cards = <libapi.CardView>[];
  for (final h in search(query: question)) {
    if (h.kind != 'card') continue;
    final c = libapi.card(id: h.key.substring('card:'.length));
    if (c != null) cards.add(c);
    if (cards.length >= 3) break;
  }
  return RouteView(
    mode: 'cards',
    topic: 'latin',
    message: cards.isEmpty
        ? tr(
            'Помічник відповідає лише українською, а за цими словами карток не '
                'знайшлося. Спробуйте інші слова або пошук у «Довідці». Якщо є '
                'загроза життю, телефонуйте 112.',
            'The AI assistant works only in Ukrainian, and no cards matched '
                'these words. Try other words or search the Guide. If a life is '
                'in danger, call 112.',
          )
        : tr(
            'Помічник відповідає лише українською. Ось картки, які знайшлися '
                'за цими словами. Якщо є загроза життю, телефонуйте 112.',
            'The AI assistant works only in Ukrainian, so here are the cards '
                'that match your words. If a life is in danger, call 112.',
          ),
    cards: cards,
  );
}

/// Номери джерел, на які посилається текст: «[1]», «[2, 3]», «[1][4]».
Set<int> citedNumbers(String text) {
  final out = <int>{};
  for (final m in RegExp(r'\[(\d+(?:\s*,\s*\d+)*)\]').allMatches(text)) {
    for (final n in m.group(1)!.split(',')) {
      final v = int.tryParse(n.trim());
      if (v != null) out.add(v);
    }
  }
  return out;
}

/// Одна відповідь помічника: текст, що надходить потоком, і джерела.
/// Відповідь, коли в бібліотеці не знайшлося жодного фрагмента. Модель
/// тоді не викликаємо: без джерела вона відповідала б своїми словами, а
/// примітка про це з'являлася лише після відповіді.
String get noSourceAnswer => tr(
  'У бібліотеці про це немає матеріалу, тож помічник не відповідатиме '
      'своїми словами. Спробуйте сформулювати інакше або пошукайте в '
      'бібліотеці. Якщо є загроза життю, телефонуйте 112.',
  'The library has nothing on this, so the assistant will not answer in its '
      'own words. Try asking differently or search the Guide. If a life is '
      'in danger, call 112.',
);

class AiAnswer {
  AiAnswer(this.question, this.sources);

  final String question;
  final List<SourceView> sources;

  /// Якщо не null, модель не викликалась: на медичні запитання, міни й
  /// кризові повідомлення застосунок показує готові картки й контакти.
  RouteView? route;
  final StringBuffer text = StringBuffer();
  bool done = false;
  String? error;

  /// Діагностика для тестів на телефонах.
  final Stopwatch clock = Stopwatch()..start();
  int? firstTokenMs;
  int chunks = 0;
  int? totalMs;

  /// Скільки токенів у відповіді (рахує токенізатор моделі після кінця).
  /// Шматки потоку не дорівнюють токенам: llamadart віддає їх пачками,
  /// тож рахунок за шматками занижував швидкість у кілька разів.
  int? tokens;

  /// Джерела під відповіддю. Поки модель пише, показуємо всі знайдені;
  /// коли закінчила — лише ті, на які вона послалась («[1]», «[2, 3]»).
  /// Інакше під «у бібліотеці цього немає» стояли п'ять карток не на тему
  /// («Напад судом» до запитання про продукти без холодильника).
  List<SourceView> get shownSources {
    if (!done) return sources;
    final cited = citedNumbers(text.toString());
    return [
      for (final s in sources)
        if (cited.contains(s.number)) s,
    ];
  }

  double? get tokensPerSecond {
    final t = totalMs, f = firstTokenMs;
    if (t == null || f == null || t <= f) return null;
    final n = tokens;
    if (n != null && n > 1) return (n - 1) * 1000 / (t - f);
    if (chunks < 2) return null;
    return (chunks - 1) * 1000 / (t - f);
  }
}

/// Обгортка над llamadart. Модель змінна: будь-який файл GGUF чи
/// LiteRT-LM з [localModels] (Gemma 4, MamayLM, Lapa, власна).
class AiService {
  LlamaEngine? _engine;
  LocalModel? _model;
  StreamSubscription<LlamaCompletionChunk>? _sub;
  AiAnswer? _current;

  LocalModel? get model => _model;

  /// Скільки тривало останнє завантаження моделі.
  Duration? lastLoadTime;
  bool get isLoaded => _engine != null;

  Future<void> load(LocalModel m) async {
    if (_model?.path == m.path && _engine != null) return;
    await unload();
    final sw = Stopwatch()..start();
    final engine = await _loadEngine(m);
    // llama.cpp створює рушій (і компілює шейдери Vulkan) лише на першій
    // генерації: без прогріву перша відповідь чекала ~24 с. Прогріваємо тут,
    // поки користувач бачить індикатор завантаження моделі.
    try {
      await engine
          .create(
            [
              // Довгий запит, як справжній з фрагментами бібліотеки: так
              // прогріваються й шляхи пакетної обробки (на першому реальному
              // запитанні було ще 18 с очікування).
              LlamaChatMessage.fromText(
                role: LlamaChatRole.user,
                text: List.filled(
                  120,
                  'Запас води, укриття, генератор, перша допомога.',
                ).join(' '),
              ),
            ],
            params: const GenerationParams(maxTokens: 2),
            enableThinking: false,
          )
          .drain<void>();
    } catch (_) {}
    try {
      backendName = await engine.getBackendName();
      gpuLayers = await engine.getResolvedGpuLayers();
    } catch (_) {
      backendName = null;
      gpuLayers = null;
    }
    _engine = engine;
    _model = m;
    lastLoadTime = sw.elapsed;
  }

  /// Чому не вдалося запустити модель на відеокарті (для діагностики).
  String? gpuError;

  /// На ПК спершу вимагаємо відеокарту (Vulkan): з `ComputeDevice.auto`
  /// llamadart тихо падав на процесор. Якщо GPU немає чи модуль не
  /// завантажився, запускаємо як раніше і запам'ятовуємо причину.
  /// Потоки задаємо явно: за замовчуванням llamadart бере лише 4, тож на
  /// 16-ядерному ПК модель працювала в кілька разів повільніше за llama.cpp.
  Future<LlamaEngine> _loadEngine(LocalModel m) async {
    final desktop = Platform.isWindows || Platform.isLinux || Platform.isMacOS;
    final cores = Platform.numberOfProcessors;
    // Логічні ядра ≈ 2 × фізичні; генерації вистачає фізичних.
    final threads = desktop ? (cores ~/ 2).clamp(4, 16) : 0;
    final batchThreads = desktop ? cores.clamp(4, 32) : 0;
    ModelParams params(ComputeDevice device) => ModelParams(
      contextSize: m.contextSize,
      device: device,
      numberOfThreads: threads,
      numberOfThreadsBatch: batchThreads,
    );
    final model = LlamaModel(ModelSource.path(m.path));
    gpuError = null;
    if (desktop && !Platform.isMacOS) {
      try {
        return await LlamaEngine.load(model, params: params(ComputeDevice.gpu));
      } catch (e) {
        gpuError = '$e';
      }
    }
    final auto = params(ComputeDevice.auto);
    try {
      return await LlamaEngine.load(model, params: auto);
    } catch (e) {
      // Робочий потік llama.cpp має 30 с, щоб запуститися. На повільному
      // пристрої (і на симуляторі iOS у CI) цього інколи не вистачає з першої
      // спроби, а з другої потік стартує: пробуємо ще раз, а не показуємо
      // помилку.
      if (!isWorkerStartTimeout(e)) rethrow;
      return LlamaEngine.load(model, params: auto);
    }
  }

  /// Де працює модель (для діагностики): назва бекенда llama.cpp
  /// (Vulkan, CUDA, Metal, CPU) і скільки шарів винесено на відеокарту.
  String? backendName;
  int? gpuLayers;

  Future<void> unload() async {
    await stop();
    final e = _engine;
    _engine = null;
    _model = null;
    await e?.dispose();
  }

  /// Ставить запитання. Кожне запитання самостійне: модель бачить лише
  /// фрагменти бібліотеки, знайдені саме під нього (так менше вигадок).
  Stream<AiAnswer> ask(String question) {
    final controller = StreamController<AiAnswer>();
    _ask(question, controller);
    return controller.stream;
  }

  Future<void> _ask(
    String question,
    StreamController<AiAnswer> controller,
  ) async {
    // Медичне запитання, міни чи криза: ШІ не відповідає своїми словами,
    // показуємо картки з дослівним текстом джерела. Працює і без моделі.
    // Запитання латиницею — так само, лише картки: модель, бібліотека й
    // захисні правила (медицина, міни, криза) розраховані на українську,
    // і англійське «how to stop bleeding» оминуло б їх.
    final route = isLatinQuestion(question)
        ? latinRoute(question, libapi.search)
        : askRoute(question: question);
    if (route.mode == 'cards') {
      controller
        ..add(
          AiAnswer(question, const [])
            ..route = route
            ..done = true,
        )
        ..close();
      return;
    }
    final engine = _engine;
    final rag = await buildRagPrompt(
      question: question,
      contextTokens: _model?.contextSize ?? 4096,
    );
    final answer = AiAnswer(question, rag.sources);
    if (rag.sources.isEmpty) {
      answer
        ..text.write(noSourceAnswer)
        ..done = true;
      controller
        ..add(answer)
        ..close();
      return;
    }
    if (engine == null) {
      answer
        ..error = 'Модель не завантажено'
        ..done = true;
      controller
        ..add(answer)
        ..close();
      return;
    }
    final messages = [
      LlamaChatMessage.fromText(role: LlamaChatRole.system, text: rag.system),
      LlamaChatMessage.fromText(role: LlamaChatRole.user, text: rag.user),
    ];
    controller.add(answer);
    _current = answer;
    _sub = engine
        .create(
          messages,
          params: const GenerationParams(maxTokens: 700, temp: 0.3, topP: 0.9),
          enableThinking: false,
        )
        .listen(
          (chunk) {
            if (chunk.text.isEmpty) return;
            answer.firstTokenMs ??= answer.clock.elapsedMilliseconds;
            answer.chunks++;
            answer.text.write(chunk.text);
            controller.add(answer);
          },
          onError: (Object e) {
            answer
              ..error = '$e'
              ..done = true;
            controller
              ..add(answer)
              ..close();
          },
          onDone: () async {
            answer.totalMs = answer.clock.elapsedMilliseconds;
            try {
              answer.tokens = await engine.getTokenCount(
                answer.text.toString(),
              );
            } catch (_) {}
            answer.done = true;
            controller
              ..add(answer)
              ..close();
          },
          cancelOnError: true,
        );
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _current?.done = true;
    _current = null;
  }
}

/// Чи це помилка «робочий потік llama.cpp не запустився вчасно». llamadart
/// загортає її в [LlamaModelException], лишаючи текст причини в `details`,
/// тож шукаємо в повному тексті винятку.
bool isWorkerStartTimeout(Object e) =>
    e is LlamaException && '$e'.contains('waiting for the llama.cpp worker');
