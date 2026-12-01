package com.rurigi.rigiflow

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * FlutterFragmentActivity (not FlutterActivity) because local_auth's
 * biometric prompt needs a FragmentActivity.
 *
 * The "rigiflow/launcher" channel opens another installed app by package
 * name. RigiFlow uses it to hand a payment over to the M-PESA app; it
 * never initiates or moves money itself.
 */
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "rigiflow/launcher")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openFirstInstalled" -> {
                        val packages = call.argument<List<String>>("packages") ?: emptyList()
                        result.success(openFirstInstalled(packages))
                    }
                    "isInstalled" -> {
                        val pkg = call.argument<String>("package") ?: ""
                        result.success(packageManager.getLaunchIntentForPackage(pkg) != null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun openFirstInstalled(packages: List<String>): String? {
        for (pkg in packages) {
            val intent = packageManager.getLaunchIntentForPackage(pkg) ?: continue
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            return try {
                startActivity(intent)
                pkg
            } catch (e: Exception) {
                null
            }
        }
        return null
    }
}
