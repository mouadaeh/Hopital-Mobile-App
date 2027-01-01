package com.example.hopital_app

import android.app.Activity
import android.content.Intent
import android.speech.RecognizerIntent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.example.hopital_app/speech_intent"
        private const val REQUEST_CODE = 4201
    }

    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startSpeechIntent(
                        call.argument<String>("locale") ?: "fr_FR",
                        result,
                    )
                    "cancel" -> {
                        pendingResult?.error("cancelled", "Speech input cancelled", null)
                        pendingResult = null
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Fallback for devices (e.g. ColorOS/Oppo) where SpeechRecognizer service is
     * disabled but Google's voice input Activity (ACTION_RECOGNIZE_SPEECH) works.
     */
    private fun startSpeechIntent(locale: String, result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("already_listening", "Already listening", null)
            return
        }
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
            )
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, locale.replace('_', '-'))
            putExtra(RecognizerIntent.EXTRA_PROMPT, "Parlez maintenant...")
            putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        }
        if (intent.resolveActivity(packageManager) == null) {
            result.error("recognizerNotAvailable", "No speech input activity", null)
            return
        }
        pendingResult = result
        @Suppress("DEPRECATION")
        startActivityForResult(intent, REQUEST_CODE)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != REQUEST_CODE) return
        val result = pendingResult ?: return
        pendingResult = null
        if (resultCode == Activity.RESULT_OK) {
            val text = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            if (text.isNullOrBlank()) {
                result.error("error_no_match", "No speech recognized", null)
            } else {
                result.success(text)
            }
        } else {
            result.error("cancelled", "Speech input cancelled", null)
        }
    }
}
