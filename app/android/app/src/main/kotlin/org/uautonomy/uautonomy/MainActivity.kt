package org.uautonomy.uautonomy

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.speech.tts.TextToSpeech
import java.util.Locale
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var tts: TextToSpeech? = null
    private var ttsUk: Boolean? = null
    private val ttsWaiting = mutableListOf<MethodChannel.Result>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Озвучка кроків картки системним синтезом мови, без інтернету.
        // Кнопку показуємо, лише якщо є український голос.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.uautonomy/tts")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "init" -> ttsInit(result)
                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        val ok = ttsUk == true && tts?.speak(
                            text, TextToSpeech.QUEUE_FLUSH, null, "step"
                        ) == TextToSpeech.SUCCESS
                        result.success(ok)
                    }
                    "stop" -> {
                        tts?.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Шлях до власного APK, щоб роздати застосунок іншим телефонам по Wi-Fi.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.uautonomy/app")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "apkPath" -> result.success(applicationInfo.sourceDir)
                    // APK збирається окремо під кожну архітектуру; щоб назвати
                    // файл для роздачі, дізнаємося, яку саме встановлено.
                    "apkAbi" -> result.success(installedAbi())
                    // Сторінка завантаження нової версії у браузері.
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url == null || !url.startsWith("https://")) {
                            result.success(false)
                        } else {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun ttsInit(result: MethodChannel.Result) {
        ttsUk?.let { result.success(it); return }
        ttsWaiting.add(result)
        if (tts != null) return
        tts = TextToSpeech(this) { status ->
            var uk = false
            if (status == TextToSpeech.SUCCESS) {
                val engine = tts
                val locale = Locale("uk", "UA")
                if (engine != null &&
                    engine.isLanguageAvailable(locale) >= TextToSpeech.LANG_AVAILABLE
                ) {
                    uk = engine.setLanguage(locale) >= TextToSpeech.LANG_AVAILABLE
                    engine.setSpeechRate(0.9f)
                }
            }
            ttsUk = uk
            ttsWaiting.forEach { it.success(uk) }
            ttsWaiting.clear()
        }
    }

    override fun onDestroy() {
        tts?.shutdown()
        tts = null
        super.onDestroy()
    }

    private fun installedAbi(): String {
        val dir = applicationInfo.nativeLibraryDir?.substringAfterLast('/') ?: ""
        return when (dir) {
            "arm64" -> "arm64-v8a"
            "arm" -> "armeabi-v7a"
            "x86_64" -> "x86_64"
            "x86" -> "x86"
            else -> Build.SUPPORTED_ABIS.firstOrNull() ?: "android"
        }
    }
}
