package odroe.ootp.authenticator

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        } else {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "odroe.ootp.authenticator/vault")
            .setMethodCallHandler { call, result ->
                if (call.method != "copy") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val clip = ClipData.newPlainText("Open Authenticator", call.arguments as String)
                clip.description.extras = PersistableBundle().apply {
                    putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
                }
                val manager = getSystemService(ClipboardManager::class.java)
                manager.setPrimaryClip(clip)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    val stamp = manager.primaryClipDescription?.timestamp
                    window.decorView.postDelayed({
                        if (stamp != null && manager.primaryClipDescription?.timestamp == stamp) {
                            manager.clearPrimaryClip()
                        }
                    }, 30_000)
                }
                result.success(null)
            }
    }
}
