package uz.aibuxgalter.ai_buxgalter

import android.app.Activity
import android.content.Intent
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var bytes: ByteArray? = null
    private val maximumBytes = 8 * 1024 * 1024

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "uz.aibuxgalter/files")
            .setMethodCallHandler { call, result ->
                if (pending != null) {
                    result.error("BUSY", "A file dialog is already open", null)
                } else if (call.method == "save") {
                    val content = call.argument<String>("content")?.toByteArray(Charsets.UTF_8)
                    if (content == null || content.size > maximumBytes) {
                        result.error("FILE_SIZE", "File exceeds 8 MiB", null)
                    } else {
                        pending = result
                        bytes = content
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = call.argument<String>("mime") ?: "application/json"
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "AI-Buxgalter.json")
                        }
                        try { startActivityForResult(intent, 49401) }
                        catch (_: Exception) { finishFileError() }
                    }
                } else if (call.method == "open") {
                    pending = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/json"
                    }
                    try { startActivityForResult(intent, 49402) }
                    catch (_: Exception) { finishFileError() }
                } else result.notImplemented()
            }
    }

    private fun finishFileError() {
        val result = pending
        pending = null
        bytes = null
        result?.error("FILE_IO", "The selected file could not be read or written", null)
    }

    @Deprecated("Used for Storage Access Framework compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != 49401 && requestCode != 49402) return
        val result = pending ?: return
        val content = bytes
        pending = null
        bytes = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(if (requestCode == 49401) false else null)
            return
        }
        Thread {
            try {
                if (requestCode == 49401) {
                    contentResolver.openOutputStream(uri, "wt").use { stream ->
                        requireNotNull(stream).write(requireNotNull(content))
                    }
                    runOnUiThread { result.success(true) }
                } else {
                    val output = ByteArrayOutputStream()
                    contentResolver.openInputStream(uri).use { stream ->
                        requireNotNull(stream)
                        val buffer = ByteArray(8192)
                        while (true) {
                            val count = stream.read(buffer)
                            if (count < 0) break
                            require(output.size() + count <= maximumBytes)
                            output.write(buffer, 0, count)
                        }
                    }
                    val text = output.toString(Charsets.UTF_8.name())
                    runOnUiThread { result.success(text) }
                }
            } catch (_: Exception) {
                runOnUiThread { result.error("FILE_IO", "The selected file could not be read or written", null) }
            }
        }.start()
    }
}
