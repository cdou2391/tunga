package tech.corecrest.tunga

import android.content.ClipData
import android.content.Intent
import android.net.Uri
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.FileProvider
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Shares only the private CSV cache, never the database or other app files. */
class ExportFileProvider : FileProvider()

internal object CsvExportFiles {
    fun validName(name: String) = Regex("[A-Za-z0-9][A-Za-z0-9._-]{0,115}\\.csv").matches(name)

    fun prepare(directory: File, bytes: ByteArray): File {
        check(directory.isDirectory || directory.mkdirs())
        val cutoff = System.currentTimeMillis() - 24 * 60 * 60 * 1000L
        directory.listFiles()?.filter { it.isFile && it.extension == "csv" && it.lastModified() < cutoff }
            ?.forEach { it.delete() }
        val file = File.createTempFile("tunga-", ".csv", directory)
        try {
            file.outputStream().use { it.write(bytes) }
            return file
        } catch (failure: Exception) {
            file.delete()
            throw failure
        }
    }
}

/** The system picker chooses the destination; no storage permission is needed. */
internal class CsvExports(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) {
    private data class Pending(val file: File, val result: MethodChannel.Result)
    private val channel = MethodChannel(messenger, "tech.corecrest.tunga/export")
    private val worker = Executors.newSingleThreadExecutor()
    private var pending: Pending? = null
    private var busy = false
    private var closed = false
    private val picker = activity.registerForActivityResult(ActivityResultContracts.CreateDocument("text/csv")) { uri ->
        finishSave(uri)
    }

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method != "save" && call.method != "share") result.notImplemented()
            else export(call, result)
        }
    }

    private fun export(call: MethodCall, result: MethodChannel.Result) {
        val filename = call.argument<String>("filename")
        val bytes = call.argument<ByteArray>("bytes")
        when {
            closed || !activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) ->
                result.error("not_foreground", "Open tunga before exporting.", null)
            busy -> result.error("export_busy", "An export is already open.", null)
            filename == null || !CsvExportFiles.validName(filename) || bytes == null || bytes.isEmpty() ->
                result.error("invalid_export", "Invalid CSV export.", null)
            else -> {
                busy = true
                worker.execute {
                    try {
                        val file = CsvExportFiles.prepare(File(activity.cacheDir, "csv_exports"), bytes)
                        activity.runOnUiThread {
                            if (closed || !activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) {
                                file.delete()
                                complete(result, error = "not_foreground")
                            } else {
                                try {
                                    if (call.method == "save") {
                                        pending = Pending(file, result)
                                        picker.launch(filename)
                                    } else {
                                        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.exports", file, filename)
                                        val send = Intent(Intent.ACTION_SEND)
                                            .setType("text/csv")
                                            .putExtra(Intent.EXTRA_STREAM, uri)
                                            .apply { clipData = ClipData.newRawUri(filename, uri) }
                                            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                        activity.startActivity(Intent.createChooser(send, "Share CSV"))
                                        complete(result)
                                    }
                                } catch (_: Exception) {
                                    pending = null
                                    file.delete()
                                    complete(result, error = "export_unavailable")
                                }
                            }
                        }
                    } catch (_: Exception) {
                        complete(result, error = "export_failed")
                    }
                }
            }
        }
    }

    private fun finishSave(uri: Uri?) {
        val request = pending ?: return
        pending = null
        worker.execute {
            try {
                if (uri == null) complete(request.result, false)
                else {
                    val output = activity.contentResolver.openOutputStream(uri, "wt")
                        ?: error("Document is not writable")
                    output.use { target -> request.file.inputStream().use { it.copyTo(target) } }
                    complete(request.result, true)
                }
            } catch (_: Exception) {
                complete(request.result, error = "save_failed")
            } finally {
                request.file.delete()
            }
        }
    }

    private fun complete(result: MethodChannel.Result, value: Any? = null, error: String? = null) {
        activity.runOnUiThread {
            busy = false
            if (error != null) result.error(error, "Could not export the CSV.", null)
            else result.success(value)
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        picker.unregister()
        pending?.let {
            it.file.delete()
            it.result.error("activity_closed", "Export was closed.", null)
        }
        pending = null
        worker.shutdown()
    }
}
