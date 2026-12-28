package com.luvdav.drawing

import android.content.pm.ActivityInfo
import android.content.res.Configuration
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity

/**
 * Phones play upright, like the installed web app; tablets either way. Checked again when the
 * screen changes, e.g. as a foldable is opened.
 */
class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        holdUpright(resources.configuration)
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
