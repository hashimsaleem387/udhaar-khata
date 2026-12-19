package com.hashim.udhaar_khata

import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// The Android screen that shows the Flutter app.
//
// It is a FlutterFragmentActivity (not FlutterActivity) because the
// fingerprint/PIN dialog of the local_auth package needs one.
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // A small "phone line" between Dart and Android, used to turn the
        // screenshot block on and off (lib/services/screen_security.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "udhaar_khata/screen_security")
            .setMethodCallHandler { call, result ->
                if (call.method == "setSecure") {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    // FLAG_SECURE blocks screenshots and screen recording, and
                    // shows a blank preview in the recent-apps screen.
                    if (enabled) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
    }
}
