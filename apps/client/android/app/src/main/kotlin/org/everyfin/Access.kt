package org.everyfin

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

/**
 * Whether the app may use what Android asks people about first. The [question] names it among those that a page asks. The answers
 * are those of `AccessAnswer` in `platform.dart`.
 */
class Access(
    private val app: Context,
    private val front: Front,
    private val permission: String,
    private val question: Int,
) {
    /** Who waits for an answer. */
    private var asker: MethodChannel.Result? = null

    /** Whether Android may say no by itself this time, without a question on the screen. */
    private var maySkip = false

    /** What people were asked about already. */
    private val asked by lazy { app.getSharedPreferences("access", Context.MODE_PRIVATE) }

    val isAllowed get() = app.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun ask(result: MethodChannel.Result) {
        val page = front.page
        if (isAllowed || page == null) {
            return result.success(if (isAllowed) "yes" else "no")
        }

        asker?.success("no")
        asker = result
        maySkip = !page.shouldShowRequestPermissionRationale(permission) && asked.getBoolean(permission, false)
        asked.edit().putBoolean(permission, true).apply()
        page.requestPermissions(arrayOf(permission), question)
    }

    /**
     * Android asks twice at most, and says no by itself from then on, without a word about it. It only tells whether it wants the app
     * to say what this is for: after the first no, but neither before that nor after the second.
     */
    fun onAnswer(page: Activity, question: Int) {
        if (question != this.question) {
            return
        }

        asker?.success(
            when {
                isAllowed -> "yes"
                maySkip && !page.shouldShowRequestPermissionRationale(permission) -> "never"
                else -> "no"
            },
        )
        asker = null
    }

    fun openSettings() {
        front.open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", app.packageName, null)))
    }
}
