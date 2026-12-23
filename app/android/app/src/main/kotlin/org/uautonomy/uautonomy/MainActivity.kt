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
    // null, поки рушій синтезу запускається; далі чи запустився.
    private var ttsReady: Boolean? = null
    private var ttsLang: String? = null
    private val ttsWaiting = mutableListOf<Pair<String, MethodChannel.Result>>()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Озвучка кроків картки системним синтезом мови, без інтернету.
        // Кнопку показуємо, лише якщо є голос мови інтерфейсу.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.uautonomy/tts")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "init" -> ttsInit(call.argument<String>("lang") ?: "uk", result)
                    "speak" -> {
                        val text = call.argument<String>("text") ?: ""
                        val lang = call.argument<String>("lang") ?: "uk"
                        val ok = ttsReady == true && ttsUse(lang) && tts?.speak(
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

    private fun ttsLocale(lang: String): Locale =
        if (lang == "en") Locale.UK else Locale("uk", "UA")

    private fun ttsHas(lang: String): Boolean {
        val engine = tts ?: return false
        return engine.isLanguageAvailable(ttsLocale(lang)) >= TextToSpeech.LANG_AVAILABLE
    }

    /// Перемикає голос на потрібну мову; false, якщо такого голосу немає.
    private fun ttsUse(lang: String): Boolean {
        if (ttsLang == lang) return true
        val engine = tts ?: return false
        if (!ttsHas(lang)) return false
        if (engine.setLanguage(ttsLocale(lang)) < TextToSpeech.LANG_AVAILABLE) return false
        ttsLang = lang
        return true
    }

    private fun ttsInit(lang: String, result: MethodChannel.Result) {
        ttsReady?.let { result.success(it && ttsUse(lang)); return }
        ttsWaiting.add(lang to result)
        if (tts != null) return
        tts = TextToSpeech(this) { status ->
            val ok = status == TextToSpeech.SUCCESS
            if (ok) tts?.setSpeechRate(0.9f)
            ttsReady = ok
            ttsWaiting.forEach { (l, r) -> r.success(ok && ttsUse(l)) }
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
