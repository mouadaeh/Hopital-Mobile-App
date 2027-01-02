package com.example.hopital_app

import android.Manifest
import android.annotation.SuppressLint
import android.content.pm.PackageManager
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.max

class MainActivity : FlutterActivity() {
    companion object {
        private const val TAG = "SpeechInput"
        private const val CHANNEL = "com.example.hopital_app/speech_intent"
        private const val REQUEST_MIC_PERMISSION = 4202
        private const val SAMPLE_RATE = 16000
        private const val MAX_RECORD_MS = 15_000
        private const val GOOGLE_SPEECH_KEY =
            "AIzaSyBOti4mM-6x9WDnZIjIeyEU21OpBXqWBgw"
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var startResult: MethodChannel.Result? = null
    private var recorder: AudioRecord? = null
    private var stopRequested = AtomicBoolean(false)
    private var cancelRequested = AtomicBoolean(false)
    private var pendingLocale: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> startSpeech(
                        call.argument<String>("locale") ?: "fr_FR",
                        result,
                    )
                    "stop" -> {
                        stopRequested.set(true)
                        result.success(null)
                    }
                    "cancel" -> {
                        cancelRequested.set(true)
                        stopRequested.set(true)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun startSpeech(locale: String, result: MethodChannel.Result) {
        if (startResult != null) {
            result.error("already_listening", "Already listening", null)
            return
        }
        startResult = result
        stopRequested.set(false)
        cancelRequested.set(false)
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            pendingLocale = locale
            requestPermissions(
                arrayOf(Manifest.permission.RECORD_AUDIO),
                REQUEST_MIC_PERMISSION,
            )
            return
        }
        Thread { recordAndTranscribe(locale) }.start()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_MIC_PERMISSION) {
            val locale = pendingLocale ?: "fr_FR"
            pendingLocale = null
            if (grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
                Thread { recordAndTranscribe(locale) }.start()
            } else {
                fail("error_permission", "Microphone permission required", null)
            }
        }
    }

    @SuppressLint("MissingPermission")
    private fun recordAndTranscribe(locale: String) {
        val minBuffer = AudioRecord.getMinBufferSize(
            SAMPLE_RATE,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuffer == AudioRecord.ERROR_BAD_VALUE || minBuffer == AudioRecord.ERROR) {
            fail("error_audio", "Audio input unavailable on this device", null)
            return
        }
        val bufferSize = max(minBuffer, SAMPLE_RATE / 10 * 2)
        val rec = try {
            AudioRecord(
                MediaRecorder.AudioSource.MIC,
                SAMPLE_RATE,
                AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT,
                bufferSize,
            )
        } catch (e: Exception) {
            fail("error_audio", e.message, e)
            return
        }
        recorder = rec
        val pcm = ByteArrayOutputStream()
        val chunk = ByteArray(bufferSize)
        val startedAt = System.currentTimeMillis()
        try {
            if (rec.state != AudioRecord.STATE_INITIALIZED) {
                fail("error_permission", "Microphone unavailable", null)
                return
            }
            rec.startRecording()
            while (!stopRequested.get() && !cancelRequested.get() &&
                System.currentTimeMillis() - startedAt < MAX_RECORD_MS
            ) {
                val read = rec.read(chunk, 0, chunk.size)
                if (read > 0) pcm.write(chunk, 0, read)
            }
        } catch (e: Exception) {
            Log.e(TAG, "Recording failed", e)
            if (!cancelRequested.get()) {
                fail("error_audio", e.message, e)
            }
            return
        } finally {
            try {
                if (rec.recordingState == AudioRecord.RECORDSTATE_RECORDING) rec.stop()
            } catch (_: Exception) {
            }
            rec.release()
            recorder = null
        }

        if (cancelRequested.get()) {
            fail("cancelled", "Speech input cancelled", null)
            return
        }
        val audio = pcm.toByteArray()
        if (audio.size < SAMPLE_RATE) {
            fail("error_no_match", "No speech detected", null)
            return
        }
        val transcript = try {
            transcribe(audio, locale.replace('_', '-'))
        } catch (e: Exception) {
            Log.e(TAG, "Transcription failed", e)
            fail("error_network", e.message, e)
            return
        }
        if (transcript.isNullOrBlank()) {
            fail("error_no_match", "No speech recognized", null)
        } else {
            succeed(transcript)
        }
    }

    private fun transcribe(pcm: ByteArray, lang: String): String? {
        val endpoint = "https://www.google.com/speech-api/v2/recognize" +
            "?client=chromium&lang=$lang&key=$GOOGLE_SPEECH_KEY"
        val conn = URL(endpoint).openConnection() as HttpURLConnection
        conn.requestMethod = "POST"
        conn.doOutput = true
        conn.connectTimeout = 10_000
        conn.readTimeout = 20_000
        conn.setRequestProperty("Content-Type", "audio/l16; rate=$SAMPLE_RATE")
        conn.outputStream.use { it.write(pcm) }
        val body = conn.inputStream.bufferedReader().use { it.readText() }
        var last: String? = null
        body.lineSequence().forEach { line ->
            if (line.isBlank()) return@forEach
            try {
                val json = JSONObject(line)
                val results = json.optJSONArray("result") ?: return@forEach
                if (results.length() > 0) {
                    val first = results.getJSONObject(0)
                    val alternatives = first.optJSONArray("alternative")
                    if (alternatives != null && alternatives.length() > 0) {
                        last = alternatives.getJSONObject(0).optString("transcript")
                    }
                }
            } catch (_: Exception) {
            }
        }
        return last
    }

    private fun succeed(value: String) {
        mainHandler.post {
            val pending = startResult
            startResult = null
            pending?.success(value)
        }
    }

    private fun fail(code: String, message: String?, throwable: Throwable?) {
        mainHandler.post {
            val pending = startResult
            startResult = null
            pending?.error(code, message, throwable)
        }
    }

    override fun onDestroy() {
        cancelRequested.set(true)
        stopRequested.set(true)
        try {
            recorder?.release()
        } catch (_: Exception) {
        }
        recorder = null
        super.onDestroy()
    }
}
