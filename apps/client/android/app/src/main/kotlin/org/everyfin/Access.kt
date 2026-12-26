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

    val isAllowed get() = app.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun ask(result: MethodChannel.Result) {
        val page = front.page
        if (isAllowed || page == null) {
            return result.success(if (isAllowed) "yes" else "no")
        }

        asker?.success("no")
        asker = result
        page.requestPermissions(arrayOf(permission), question)
    }

    /**
     * Android asks twice at most, and says no by itself from then on. It tells that by wanting no word about what this is for, as it
     * also does when somebody went back from the first question. The settings help both of them.
     */
    fun onAnswer(page: Activity, question: Int) {
        if (question != this.question) {
            return
        }

        asker?.success(
            when {
                isAllowed -> "yes"
                page.shouldShowRequestPermissionRationale(permission) -> "no"
                else -> "never"
            },
        )
        asker = null
    }

    fun openSettings() {
        front.open(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", app.packageName, null)))
    }
}
