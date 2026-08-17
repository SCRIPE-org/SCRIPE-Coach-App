package com.scripe.coach

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Screenshot/backgrounding privacy (design spec 9.5).
 *
 * FLAG_SECURE is set exactly once here, in [onCreate], unconditionally --
 * before any Dart code runs -- and is never cleared or re-applied
 * anywhere else in the app. This is deliberate: Flutter renders the whole
 * app inside a single Android window, so toggling FLAG_SECURE on and off
 * around specific screens (e.g. "only protect the evaluation screen") is
 * OWASP's documented failure mode for this control -- the flag can end up
 * off during exactly the transition frame a screen recording would
 * capture. Blanket, permanent screenshot/recording protection for the
 * whole app is the safe choice for youth-sports data.
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.scripe.coach/screen_privacy"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // Diagnostic only -- see ScreenPrivacy's Dart doc
                    // comment. The protection itself does not depend on
                    // this ever being called.
                    "isEnabled" -> {
                        val secure = (window.attributes.flags and
                            WindowManager.LayoutParams.FLAG_SECURE) != 0
                        result.success(secure)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
