import 'package:flutter_test/flutter_test.dart';
import 'package:llamadart/llamadart.dart';
import 'package:uautonomy/ai/ai_service.dart';

void main() {
  test('таймаут запуску робочого потоку llama.cpp розпізнається', () {
    final wrapped = LlamaModelException(
      'Failed to load model from <model>',
      'Timed out after 30000 ms waiting for the llama.cpp worker to '
          'initialize its backend. The native runtime may be unavailable '
          'or unresponsive.',
    );
    expect(isWorkerStartTimeout(wrapped), isTrue);
    expect(
      isWorkerStartTimeout(
        LlamaBackendInitializationException(
          'Timed out after 30000 ms waiting for the llama.cpp worker to '
          'initialize its backend.',
        ),
      ),
      isTrue,
    );
  });

  test('інші помилки завантаження не повторюються', () {
    expect(
      isWorkerStartTimeout(
        LlamaModelException('Failed to load model from <model>', 'bad magic'),
      ),
      isFalse,
    );
    expect(isWorkerStartTimeout(StateError('x')), isFalse);
  });
}
