package tech.corecrest.tunga

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.ContactsContract.CommonDataKinds.Phone
import androidx.activity.result.contract.ActivityResultContracts
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Lets the person pick one phone number from their contacts. The system picker
 * shows the contacts and hands back only the one chosen, so no contacts
 * permission is needed and nothing else is read.
 */
internal class ContactPicker(
    private val activity: FlutterFragmentActivity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "tech.corecrest.tunga/contacts")
    private var pending: MethodChannel.Result? = null
    private var closed = false

    private val picker = activity.registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) { result -> finish(if (result.resultCode == Activity.RESULT_OK) result.data?.data else null) }

    init {
        channel.setMethodCallHandler { call, result ->
            val foreground = !closed &&
                activity.lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            when {
                call.method != "pick" -> result.notImplemented()
                !foreground -> result.error("not_foreground", "Open tunga first.", null)
                pending != null -> result.error("busy", "Contacts are already open.", null)
                else -> {
                    pending = result
                    try {
                        picker.launch(Intent(Intent.ACTION_PICK, Phone.CONTENT_URI))
                    } catch (_: Exception) {
                        pending = null
                        result.error("unavailable", "No contacts app.", null)
                    }
                }
            }
        }
    }

    private fun finish(uri: Uri?) {
        val result = pending ?: return
        pending = null
        if (uri == null) {
            result.success(null)
            return
        }
        try {
            activity.contentResolver.query(
                uri,
                arrayOf(Phone.DISPLAY_NAME, Phone.NUMBER),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    result.success(
                        mapOf(
                            "name" to cursor.getString(0),
                            "number" to cursor.getString(1),
                        ),
                    )
                    return
                }
            }
            result.success(null)
        } catch (_: Exception) {
            result.error("unreadable", "Couldn't read that contact.", null)
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
        picker.unregister()
        pending?.error("activity_closed", "Closed.", null)
        pending = null
    }
}
