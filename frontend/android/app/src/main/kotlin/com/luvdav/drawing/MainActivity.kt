package com.luvdav.drawing

import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.os.VibrationEffect
import android.os.Vibrator
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Phones play upright, like the installed web app; tablets either way. Checked again when the
 * screen changes, e.g. as a foldable is opened.
 *
 * It also buzzes the phone for the game (`buzz_device.dart`): Flutter's own haptic feedback has no
 * length.
 */
class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        holdUpright(resources.configuration)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.luvdav.drawing/buzz")
            .setMethodCallHandler { call, result ->
                buzz((call.arguments as Number).toLong())
                result.success(null)
            }
    }

    private fun buzz(milliseconds: Long) {
        val vibrator = getSystemService(Vibrator::class.java) ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(
                VibrationEffect.createOneShot(milliseconds, VibrationEffect.DEFAULT_AMPLITUDE)
            )
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(milliseconds)
        }
    }

    override fun onConfigurationChanged(newConfig: Configuration) {
        super.onConfigurationChanged(newConfig)
        holdUpright(newConfig)
    }

    private fun holdUpright(configuration: Configuration) {
        // The same limit as `UprightOnPhones.phoneShortestSide`.
        requestedOrientation =
            if (configuration.smallestScreenWidthDp < 600) {
                ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
            } else {
                ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            }
    }
}
