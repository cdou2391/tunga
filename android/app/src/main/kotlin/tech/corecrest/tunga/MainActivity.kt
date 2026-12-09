package tech.corecrest.tunga

import android.Manifest
import android.app.UiModeManager
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.os.Process
import android.view.WindowManager
import androidx.lifecycle.Lifecycle
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    /** A code waiting for the Phone permission, the wallet it's for, if any. */
    private var waitingForPermission: Triple<String, String?, MethodChannel.Result>? = null
    private var waitingForSms: MethodChannel.Result? = null
    private var waitingForNotifications: MethodChannel.Result? = null
    private var restartingForUpdate = false
    private var csvExports: CsvExports? = null
    private var backupFiles: BackupFiles? = null
    private var contactPicker: ContactPicker? = null
    private var placeReader: PlaceReader? = null
    private var qrScanner: QrScanner? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        csvExports = CsvExports(this, flutterEngine.dartExecutor.binaryMessenger)
        backupFiles = BackupFiles(this, flutterEngine.dartExecutor.binaryMessenger)
        contactPicker = ContactPicker(this, flutterEngine.dartExecutor.binaryMessenger)
        placeReader = PlaceReader(this, flutterEngine.dartExecutor.binaryMessenger)
        qrScanner = QrScanner(this, flutterEngine.dartExecutor.binaryMessenger)
        BkApp(this, flutterEngine.dartExecutor.binaryMessenger)
        Haptics(this, flutterEngine.dartExecutor.binaryMessenger)
        // The camera shown inside tunga's own scan screen.
        flutterEngine.platformViewsController.registry.registerViewFactory(
            QrCameraViewFactory.VIEW_TYPE,
            QrCameraViewFactory(this, flutterEngine.dartExecutor.binaryMessenger),
        )
        // Remember the initial choices before access can be granted elsewhere.
        // A settings failure is closed to capture and remains visible in Profile.
        MessageSenderPreferences.enabled(this)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.corecrest.tunga/updates",
        ).setMethodCallHandler { call, result ->
            when {
                call.method != "restart" -> result.notImplemented()
                !lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) ->
                    result.error("not_foreground", "Open tunga before restarting.", null)
                restartingForUpdate -> result.success(null)
                else -> {
                    try {
                        restartingForUpdate = true
                        startActivity(
                            Intent(this, UpdateRestartActivity::class.java)
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                .putExtra(UpdateRestartActivity.ORIGINAL_PID, Process.myPid()),
                        )
                        result.success(null)
                    } catch (_: RuntimeException) {
                        restartingForUpdate = false
                        result.error("restart_failed", "Could not restart tunga.", null)
                    }
                }
            }
        }
        // The launch screen is drawn before Flutter starts, so Android is told
        // whether tunga is dark for it to match.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.corecrest.tunga/theme",
        ).setMethodCallHandler { call, result ->
            if (call.method != "setDark") {
                result.notImplemented()
            } else {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    getSystemService(UiModeManager::class.java)?.setApplicationNightMode(
                        if (call.arguments == true) UiModeManager.MODE_NIGHT_YES
                        else UiModeManager.MODE_NIGHT_NO,
                    )
                }
                result.success(null)
            }
        }
        // While the app lock is on, keep balances out of the app switcher's
        // preview, screenshots and screen recordings.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.corecrest.tunga/screen",
        ).setMethodCallHandler { call, result ->
            val hidden = call.argument<Boolean>("hidden")
            when {
                call.method != "setHidden" -> result.notImplemented()
                hidden == null -> result.error("invalid", "Say whether to hide it.", null)
                else -> {
                    if (hidden) {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    } else {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                    }
                    result.success(null)
                }
            }
        }
        // Opens tunga's own pages, such as the privacy policy, in the browser.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.corecrest.tunga/links",
        ).setMethodCallHandler { call, result ->
            val url = call.argument<String>("url")
            when {
                call.method != "open" -> result.notImplemented()
                url == null || !(
                    url.startsWith("https://corecrest.tech/") ||
                        url.startsWith("https://tunga.corecrest.tech/")
                ) ->
                    result.error("invalid_url", "Only tunga's own pages open here.", null)
                else -> result.success(
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                        true
                    } catch (_: ActivityNotFoundException) {
                        false
                    },
                )
            }
        }
        val messages = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.corecrest.tunga/messages",
        )
        messages.setMethodCallHandler { call, result ->
            when (call.method) {
                "isEnabled" -> result.success(ProviderMessageListener.isEnabled(this))
                "senderSettings" -> {
                    try {
                        result.success(MessageSenderPreferences.read(this))
                    } catch (_: Exception) {
                        result.error("settings_unavailable", "Could not read sender settings.", null)
                    }
                }
                "setSenderEnabled" -> {
                    val sender = call.argument<String>("sender")
                    val enabled = call.argument<Boolean>("enabled")
                    if (sender !in MessageSenders.ids || enabled == null) {
                        result.error("invalid_sender", "Choose a supported sender ID.", null)
                    } else {
                        try {
                            MessageSenderPreferences.setEnabled(this, sender!!, enabled)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("not_saved", "Could not save sender settings.", null)
                        }
                    }
                }
                "active" -> result.success(ProviderMessageListener.active())
                "activeNotices" -> result.success(ProviderMessageListener.activeNotices(this))
                "acknowledgeNotice" -> {
                    call.argument<String>("body")?.let { ServiceNoticeQueue.acknowledge(this, it) }
                    result.success(null)
                }
                "openSettings" -> {
                    startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    result.success(null)
                }
                "hasSmsAccess" -> result.success(ProviderSms.hasAccess(this))
                "requestSmsAccess" -> requestSmsAccess(result)
                "openAppSettings" -> {
                    startActivity(
                        Intent(
                            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                            Uri.fromParts("package", packageName, null),
                        ),
                    )
                    result.success(null)
                }
                "unreadSms" -> result.success(ProviderSms.unread(this).map { it.toMap() })
                "smsSince" -> {
                    val since = call.argument<Number>("since")?.toLong()
                    if (since == null) {
                        result.error("invalid", "Say from when.", null)
                    } else {
                        // Thousands of texts can take a moment, so not on the main thread.
                        Thread {
                            val texts = try {
                                ProviderSms.since(this, since).map { it.toMap() }
                            } catch (_: Exception) {
                                null
                            }
                            runOnUiThread {
                                if (texts == null) {
                                    result.error("unreadable", "Couldn't read the texts.", null)
                                } else {
                                    result.success(texts)
                                }
                            }
                        }.start()
                    }
                }
                "acknowledgeSms" -> {
                    ProviderSms.acknowledge(this)
                    PhoneNotices.clearNewTexts(this)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Planned payment reminders: Dart sends the whole list each time.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.corecrest.tunga/reminders",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "sync" -> {
                    val reminders = PlannedReminders.fromDart(call.argument<Any>("reminders"))
                    if (reminders == null) {
                        result.error("invalid", "Send a list of reminders.", null)
                    } else {
                        try {
                            PlannedReminders.sync(this, reminders)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("not_saved", "Could not set reminders.", null)
                        }
                    }
                }
                "requestAccess" -> requestNotificationAccess(result)
                "noticesEnabled" -> result.success(PhoneNotices.isEnabled(this))
                "setNoticesEnabled" -> {
                    val enabled = call.argument<Boolean>("enabled")
                    if (enabled == null) {
                        result.error("invalid", "Say whether to notify.", null)
                    } else {
                        try {
                            PhoneNotices.setEnabled(this, enabled)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("not_saved", "Could not save the setting.", null)
                        }
                    }
                }
                "accountFound" -> {
                    val key = call.argument<String>("key")
                    val name = call.argument<String>("name")
                    if (key != null && name != null) PhoneNotices.accountFound(this, key, name)
                    result.success(null)
                }
                "openSettings" -> {
                    startActivity(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            Intent(
                                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                                Uri.fromParts("package", packageName, null),
                            )
                        },
                    )
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        ProviderMessageListener.onMessage = { messages.invokeMethod("message", it) }
        ProviderMessageListener.onNotice = { messages.invokeMethod("notice", it) }
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "tech.corecrest.tunga/ussd",
        ).setMethodCallHandler { call, result ->
            val code = call.argument<String>("code")
            // "openOn" dials through the SIM on that wallet's network.
            val network = call.argument<String>("network")
            val needed = listOfNotNull(
                Manifest.permission.CALL_PHONE,
                Manifest.permission.READ_PHONE_STATE.takeIf { network != null },
            ).filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
            when {
                call.method != "open" && call.method != "openOn" -> result.notImplemented()
                code == null -> answer(result, network, SimCards.Dialled.FAILED)
                needed.isEmpty() -> answer(result, network, dial(code, network))
                else -> {
                    // A request still waiting can't have dialled anything.
                    waitingForPermission?.let { (_, waitingNetwork, waiting) ->
                        answer(waiting, waitingNetwork, SimCards.Dialled.FAILED)
                    }
                    waitingForPermission = Triple(code, network, result)
                    requestPermissions(needed.toTypedArray(), CALL_PERMISSION_REQUEST)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        PhoneNotices.appVisible = true
        // tunga reads the waiting texts now.
        PhoneNotices.clearNewTexts(this)
    }

    override fun onPause() {
        PhoneNotices.appVisible = false
        super.onPause()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        csvExports?.close()
        csvExports = null
        backupFiles?.close()
        backupFiles = null
        contactPicker?.close()
        contactPicker = null
        placeReader?.close()
        placeReader = null
        qrScanner?.close()
        qrScanner = null
        ProviderMessageListener.onMessage = null
        ProviderMessageListener.onNotice = null
        waitingForSms = null
        waitingForNotifications = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /** Asks for both SMS permissions. Answers granted, denied, or blocked when
     * Android won't ask again. */
    private fun requestSmsAccess(result: MethodChannel.Result) {
        val needed = arrayOf(Manifest.permission.READ_SMS, Manifest.permission.RECEIVE_SMS)
        if (needed.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }) {
            result.success("granted")
            return
        }
        // A request still waiting is answered as denied.
        waitingForSms?.success("denied")
        waitingForSms = result
        requestPermissions(needed, SMS_PERMISSION_REQUEST)
    }

    /** Asks to show notifications on Android 13 and later. Answers granted,
     * denied, or blocked when Android won't ask again. */
    private fun requestNotificationAccess(result: MethodChannel.Result) {
        if (PlannedReminders.canNotify(this)) {
            result.success("granted")
            return
        }
        waitingForNotifications?.success("denied")
        waitingForNotifications = result
        requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            NOTIFICATION_PERMISSION_REQUEST,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (placeReader?.onPermissionResult(requestCode) == true) return
        if (qrScanner?.onPermissionResult(requestCode) == true) return
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST) {
            val result = waitingForNotifications ?: return
            waitingForNotifications = null
            result.success(
                when {
                    PlannedReminders.canNotify(this) -> "granted"
                    shouldShowRequestPermissionRationale(
                        Manifest.permission.POST_NOTIFICATIONS,
                    ) -> "denied"
                    else -> "blocked"
                },
            )
            return
        }
        if (requestCode == SMS_PERMISSION_REQUEST) {
            val result = waitingForSms ?: return
            waitingForSms = null
            result.success(
                when {
                    ProviderSms.hasAccess(this) -> "granted"
                    shouldShowRequestPermissionRationale(Manifest.permission.READ_SMS) -> "denied"
                    else -> "blocked"
                },
            )
            return
        }
        if (requestCode != CALL_PERMISSION_REQUEST) return
        val (code, network, result) = waitingForPermission ?: return
        waitingForPermission = null
        // Without seeing the SIMs, it still dials, through the one for calls.
        val canCall = checkSelfPermission(Manifest.permission.CALL_PHONE) ==
            PackageManager.PERMISSION_GRANTED
        answer(result, network, if (canCall) dial(code, network) else SimCards.Dialled.FAILED)
    }

    /** "open" answers whether it opened; "openOn" says how it went. */
    private fun answer(result: MethodChannel.Result, network: String?, dialled: SimCards.Dialled) =
        if (network == null) {
            result.success(dialled == SimCards.Dialled.OPENED)
        } else {
            result.success(dialled.wire)
        }

    /** Dials directly, so the person only sees the provider's PIN prompt. */
    private fun dial(code: String, network: String?): SimCards.Dialled =
        if (network != null) {
            SimCards.dial(this, code, network)
        } else {
            try {
                startActivity(Intent(Intent.ACTION_CALL, Uri.parse("tel:${Uri.encode(code)}")))
                SimCards.Dialled.OPENED
            } catch (_: ActivityNotFoundException) {
                SimCards.Dialled.FAILED
            } catch (_: SecurityException) {
                SimCards.Dialled.FAILED
            }
        }

    private companion object {
        const val CALL_PERMISSION_REQUEST = 4101
        const val SMS_PERMISSION_REQUEST = 4102
        const val NOTIFICATION_PERMISSION_REQUEST = 4103
    }
}
