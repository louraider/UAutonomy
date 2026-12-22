import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uautonomy/l10n.dart';

/// Озвучка кроків картки системним синтезом мови (Android), без інтернету.
/// Доступна, лише якщо на пристрої є голос мови інтерфейсу (українська
/// чи англійська).
class Speech {
  Speech._();

  static const _channel = MethodChannel('org.uautonomy/tts');

  /// Чи є голос мови інтерфейсу. Стає `true` після [ensure], якщо так.
  static final available = ValueNotifier<bool>(false);

  /// Платформа вміє озвучувати (тести вмикають вручну).
  @visibleForTesting
  static bool supported = Platform.isAndroid;

  static Future<void>? _init;
  static AppLang? _initLang;
  static bool _listening = false;

  /// Перевіряє один раз на мову, чи є голос. Після зміни мови
  /// інтерфейсу перевіряє знову.
  static Future<bool> ensure() async {
    if (!supported) return false;
    if (!_listening) {
      _listening = true;
      appLang.addListener(_onLang);
    }
    if (_initLang != lang) {
      _initLang = lang;
      final l = lang.name;
      _init = () async {
        try {
          available.value =
              await _channel.invokeMethod<bool>('init', {'lang': l}) ?? false;
        } catch (_) {
          available.value = false;
        }
      }();
    }
    await _init;
    return available.value;
  }

  static void _onLang() {
    if (_initLang == lang) return;
    stop();
    available.value = false;
    ensure();
  }

  static Future<void> speak(String text) async {
    if (!available.value) return;
    try {
      await _channel.invokeMethod<bool>('speak', {
        'text': text,
        'lang': lang.name,
      });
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
    _initLang = null;
    available.value = false;
  }
}

/// Текст сторінки «Після кроків» для читання вголос.
String warningsSpeech(List<String> warnings) => warnings.isEmpty
    ? tr('Кроки закінчено.', 'Those were all the steps.')
    : '${tr('Чого не робити.', 'Do not.')} ${warnings.join(' ')}';

/// Крок для читання вголос: «Крок 2. …».
String stepSpeech(int i, String step) =>
    '${tr('Крок', 'Step')} ${i + 1}. $step';
