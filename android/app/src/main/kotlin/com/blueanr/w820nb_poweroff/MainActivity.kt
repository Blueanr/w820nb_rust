package com.blueanr.w820nb_poweroff

import android.content.Context
import android.media.AudioManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.blueanr.w820nb/platform"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isSystemAudioPlaying" -> {
                    val audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager
                    var active = audioManager?.isMusicActive == true
                    if (!active && audioManager != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        active = audioManager.activePlaybackConfigurations.isNotEmpty()
                    }
                    result.success(active)
                }
                else -> result.notImplemented()
            }
        }
    }
}
