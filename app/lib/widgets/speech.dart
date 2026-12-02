import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Озвучка кроків картки системним синтезом мови (Android), без інтернету.
/// Доступна, лише якщо на пристрої є український голос.
class Speech {
  Speech._();

  static const _channel = MethodChannel('org.uautonomy/tts');

  /// Чи є український голос. Стає `true` після [ensure], якщо так.
  static final available = ValueNotifier<bool>(false);

  /// Платформа вміє озвучувати (тести вмикають вручну).
  @visibleForTesting
  static bool supported = Platform.isAndroid;

  static Future<void>? _init;

  /// Запускає синтез мови один раз і каже, чи є український голос.
  static Future<bool> ensure() async {
    if (!supported) return false;
    await (_init ??= () async {
      try {
        available.value = await _channel.invokeMethod<bool>('init') ?? false;
      } catch (_) {
        available.value = false;
      }
    }());
    return available.value;
  }

  static Future<void> speak(String text) async {
    if (!available.value) return;
    try {
      await _channel.invokeMethod<bool>('speak', {'text': text});
    } catch (_) {}
  }

  static Future<void> stop() async {
    if (!available.value) return;
    try {
      await _channel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  @visibleForTesting
  static void reset() {
    _init = null;
    available.value = false;
  }
}

/// Текст сторінки «Після кроків» для читання вголос.
String warningsSpeech(List<String> warnings) => warnings.isEmpty
    ? 'Кроки закінчено.'
    : 'Чого не робити. ${warnings.join(' ')}';
