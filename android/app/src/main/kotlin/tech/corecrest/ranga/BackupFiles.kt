package tech.corecrest.ranga

import android.net.Uri
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors

/**
 * Saves an encrypted backup where the person picks, and reads one back. The
 * system picker chooses the file; no storage permission is needed.
 */
internal class BackupFiles(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "tech.corecrest.ranga/backup")
    private val worker = Executors.newSingleThreadExecutor()
    private var pendingSave: Pair<ByteArray, MethodChannel.Result>? = null
    private var pendingOpen: MethodChannel.Result? = null
    private var closed = false

    private val saver = activity.registerForActivityResult(
        ActivityResultContracts.CreateDocument("application/octet-stream"),
    ) { uri -> finishSave(uri) }

    private val opener = activity.registerForActivityResult(
        ActivityResultContracts.OpenDocument(),
    ) { uri -> finishOpen(uri) }

    init {
        channel.setMethodCallHandler { call, result ->
            val foreground = !closed &&
                activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            when {
                call.method != "save" && call.method != "open" -> result.notImplemented()
                !foreground -> result.error("not_foreground", "Open Ranga first.", null)
                pendingSave != null || pendingOpen != null ->
                    result.error("busy", "A file picker is already open.", null)
                call.method == "save" -> {
                    val filename = call.argument<String>("filename")
                    val bytes = call.argument<ByteArray>("bytes")
                    if (filename == null || !validName(filename) || bytes == null || bytes.isEmpty()) {
                        result.error("invalid_backup", "Invalid backup.", null)
                    } else {
                        pendingSave = bytes to result
                        try {
                            saver.launch(filename)
                        } catch (_: Exception) {
                            pendingSave = null
                            result.error("unavailable", "No file picker.", null)
                        }
                    }
                }
                else -> {
                    pendingOpen = result
                    try {
                        opener.launch(arrayOf("*/*"))
                    } catch (_: Exception) {
                        pendingOpen = null
                        result.error("unavailable", "No file picker.", null)
                    }
                }
            }
        }
    }

    private fun finishSave(uri: Uri?) {
        val (bytes, result) = pendingSave ?: return
        pendingSave = null
        if (uri == null) {
            result.success(false)
            return
        }
        worker.execute {
            try {
                val output = activity.contentResolver.openOutputStream(uri, "wt")
                    ?: error("Document is not writable")
                output.use { it.write(bytes) }
                activity.runOnUiThread { result.success(true) }
            } catch (_: Exception) {
                activity.runOnUiThread { result.error("save_failed", "Could not save the backup.", null) }
            }
        }
    }

    private fun finishOpen(uri: Uri?) {
        val result = pendingOpen ?: return
        pendingOpen = null
        if (uri == null) {
            result.success(null)
            return
        }
        worker.execute {
            try {
                val input = activity.contentResolver.openInputStream(uri)
                    ?: error("Document is not readable")
                val bytes = input.use { source ->
                    val buffer = ByteArrayOutputStream()
                    val chunk = ByteArray(64 * 1024)
                    while (true) {
                        val read = source.read(chunk)
                        if (read < 0) break
                        buffer.write(chunk, 0, read)
                        check(buffer.size() <= MAX_BYTES) { "Too large" }
                    }
                    buffer.toByteArray()
                }
                activity.runOnUiThread { result.success(bytes) }
            } catch (_: Exception) {
                activity.runOnUiThread { result.error("open_failed", "Could not read the file.", null) }
            }
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        saver.unregister()
        opener.unregister()
        pendingSave?.second?.error("activity_closed", "Closed.", null)
        pendingOpen?.error("activity_closed", "Closed.", null)
        pendingSave = null
        pendingOpen = null
        worker.shutdown()
    }

    companion object {
        private const val MAX_BYTES = 256 * 1024 * 1024

        fun validName(name: String) =
            Regex("[A-Za-z0-9][A-Za-z0-9._-]{0,115}\\.ranga").matches(name)
    }
}
