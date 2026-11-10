package tech.corecrest.ranga

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.os.Process

/** A short-lived separate process gives Android time to relaunch a fresh engine. */
class UpdateRestartActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val originalPid = intent.getIntExtra(ORIGINAL_PID, -1)
        if (originalPid <= 0 || originalPid == Process.myPid()) {
            finish()
            return
        }
        // No storage is cleared. Committed ledger writes and encrypted keys stay on disk.
        Process.killProcess(originalPid)
        startActivity(
            Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK),
        )
        finish()
        Process.killProcess(Process.myPid())
    }

    companion object {
        const val ORIGINAL_PID = "ranga.update.original_pid"
    }
}
