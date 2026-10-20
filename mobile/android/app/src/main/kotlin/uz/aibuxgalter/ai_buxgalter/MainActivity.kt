package uz.aibuxgalter.ai_buxgalter

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null
    private var bytes: ByteArray? = null
    private var pendingMethod: String? = null
    private val maximumBytes = 64 * 1024 * 1024

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "uz.aibuxgalter/files")
            .setMethodCallHandler { call, result ->
                if (call.method == "writeBackup") {
                    val content = call.argument<ByteArray>("bytes")
                    val folder = call.argument<String>("folder")
                    val name = call.argument<String>("name")
                    if (content == null || content.size > maximumBytes || folder == null || name == null ||
                        !name.matches(Regex("[A-Za-z0-9_.-]{1,180}"))) {
                        result.error("FILE_SIZE", "Invalid file or file exceeds 64 MiB", null)
                    } else writeBackup(folder, name, content, result)
                } else if (pending != null) {
                    result.error("BUSY", "A file dialog is already open", null)
                } else if (call.method == "save" || call.method == "saveBytes") {
                    val content = if (call.method == "saveBytes") call.argument<ByteArray>("bytes")
                        else call.argument<String>("content")?.toByteArray(Charsets.UTF_8)
                    if (content == null || content.size > maximumBytes) {
                        result.error("FILE_SIZE", "File exceeds 64 MiB", null)
                    } else {
                        pending = result
                        bytes = content
                        pendingMethod = call.method
                        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = call.argument<String>("mime") ?: "application/json"
                            putExtra(Intent.EXTRA_TITLE, call.argument<String>("name") ?: "AI-Buxgalter.json")
                        }
                        try { startActivityForResult(intent, 49401) }
                        catch (_: Exception) { finishFileError() }
                    }
                } else if (call.method == "open" || call.method == "openBytes") {
                    pending = result
                    pendingMethod = call.method
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    try { startActivityForResult(intent, 49402) }
                    catch (_: Exception) { finishFileError() }
                } else if (call.method == "chooseBackupFolder") {
                    pending = result
                    pendingMethod = call.method
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
                    }
                    try { startActivityForResult(intent, 49403) }
                    catch (_: Exception) { finishFileError() }
                } else result.notImplemented()
            }
    }

    private fun finishFileError() {
        val result = pending
        pending = null; bytes = null; pendingMethod = null
        result?.error("FILE_IO", "The selected file could not be read or written", null)
    }

    private fun readBounded(uri: Uri): ByteArray {
        val output = ByteArrayOutputStream()
        contentResolver.openInputStream(uri).use { stream ->
            requireNotNull(stream)
            val buffer = ByteArray(65536)
            while (true) {
                val count = stream.read(buffer)
                if (count < 0) break
                require(output.size() + count <= maximumBytes)
                output.write(buffer, 0, count)
            }
        }
        return output.toByteArray()
    }

    private fun writeBackup(folder: String, name: String, content: ByteArray, result: MethodChannel.Result) {
        Thread {
            var created: Uri? = null
            try {
                val tree = Uri.parse(folder)
                require(tree.scheme == "content")
                val parent = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
                created = DocumentsContract.createDocument(contentResolver, parent, "application/octet-stream", name)
                val uri = requireNotNull(created)
                contentResolver.openOutputStream(uri, "wt").use { stream ->
                    requireNotNull(stream).write(content)
                    stream.flush()
                }
                val digest = MessageDigest.getInstance("SHA-256")
                require(digest.digest(readBounded(uri)).contentEquals(digest.digest(content)))
                runOnUiThread { result.success(true) }
            } catch (_: Exception) {
                // Only the incomplete file created by this invocation may be removed.
                created?.let { uri -> try { DocumentsContract.deleteDocument(contentResolver, uri) } catch (_: Exception) {} }
                runOnUiThread { result.error("FOLDER_ACCESS", "Backup folder is unavailable; select it again", null) }
            }
        }.start()
    }

    @Deprecated("Used for Storage Access Framework compatibility")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode !in 49401..49403) return
        val result = pending ?: return
        val content = bytes
        val method = pendingMethod
        pending = null; bytes = null; pendingMethod = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(if (requestCode == 49401) false else null)
            return
        }
        if (requestCode == 49403) {
            try {
                val flags = (data?.flags ?: 0) and (Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
                require(flags and Intent.FLAG_GRANT_READ_URI_PERMISSION != 0 && flags and Intent.FLAG_GRANT_WRITE_URI_PERMISSION != 0)
                contentResolver.takePersistableUriPermission(uri, flags)
                result.success(uri.toString())
            } catch (_: Exception) { result.error("FOLDER_ACCESS", "The selected folder cannot retain access", null) }
            return
        }
        Thread {
            try {
                if (requestCode == 49401) {
                    contentResolver.openOutputStream(uri, "wt").use { stream ->
                        requireNotNull(stream).write(requireNotNull(content))
                        stream.flush()
                    }
                    runOnUiThread { result.success(true) }
                } else {
                    val received = readBounded(uri)
                    runOnUiThread { result.success(if (method == "openBytes") received else received.toString(Charsets.UTF_8)) }
                }
            } catch (_: Exception) {
                runOnUiThread { result.error("FILE_IO", "The selected file could not be read or written", null) }
            }
        }.start()
    }
}
