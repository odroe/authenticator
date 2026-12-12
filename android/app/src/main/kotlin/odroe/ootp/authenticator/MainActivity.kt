package odroe.ootp.authenticator

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.os.Build
import android.os.Bundle
import android.os.PersistableBundle
import android.view.WindowManager
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.lifecycle.lifecycleScope
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.IOException

class MainActivity : FlutterFragmentActivity() {
    private var selection: MethodChannel.Result? = null
    private val picker = registerForActivityResult(PickVisualMedia()) { uri ->
        val reply = selection ?: return@registerForActivityResult
        selection = null
        if (uri == null) {
            reply.success(null)
            return@registerForActivityResult
        }
        lifecycleScope.launch {
            val image = try {
                withContext(Dispatchers.IO) { InputImage.fromFilePath(applicationContext, uri) }
            } catch (_: IOException) {
                reply.error("image", null, null)
                return@launch
            } catch (_: SecurityException) {
                reply.error("access", null, null)
                return@launch
            }
            val options = BarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
            val scanner = BarcodeScanning.getClient(options)
            scanner.process(image).addOnCompleteListener { task ->
                scanner.close()
                val code = if (task.isSuccessful) task.result.singleOrNull()?.rawValue else null
                if (code == null) reply.error("invalidQR", null, null) else reply.success(code)
            }
        }
    }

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
                when (call.method) {
                    "copy" -> {
                        copy(call.arguments as String)
                        result.success(null)
                    }
                    "readQR" -> {
                        selection = result
                        picker.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun copy(value: String) {
        val clip = ClipData.newPlainText("Open Authenticator", value)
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
    }
}
