package com.micbol.player

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Shares a saved clip with another app (S5). Plain Android "send" — no extra package.
 *
 * Channel "com.micbol.player/share":
 *   share({target, title, whatsapp}) -> null. [target] = a content:// address (Android 10+, Music/MICBOL Player)
 *   or a file path (Android 7–9, the app's own music folder; shared through FileProvider).
 *   whatsapp = true: straight to WhatsApp (or WhatsApp Business); error "no_whatsapp" when neither is installed.
 *   shareText({text}) -> null: sends plain text (D-37: the notes prompt, to Gemini, ChatGPT or any app).
 */
class ShareHelper(private val context: Context) : MethodChannel.MethodCallHandler {
    private var activity: Activity? = null

    fun attach(screen: Activity) {
        activity = screen
    }

    fun detach(screen: Activity) {
        if (activity === screen) activity = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "share" -> share(call, result)
            "shareText" -> shareText(call, result)
            else -> result.notImplemented()
        }
    }

    private fun share(call: MethodCall, result: MethodChannel.Result) {
        val target = call.argument<String>("target")
        val title = call.argument<String>("title") ?: ""
        val whatsapp = call.argument<Boolean>("whatsapp") ?: false
        val screen = activity
        if (target.isNullOrEmpty()) {
            result.error("bad_request", "Nothing to share", null)
            return
        }
        if (screen == null) {
            result.error("no_screen", "The app screen is not open", null)
            return
        }
        val uri = try {
            if (target.startsWith("content://")) {
                Uri.parse(target)
            } else {
                FileProvider.getUriForFile(context, context.packageName + ".files", File(target))
            }
        } catch (e: IllegalArgumentException) {
            result.error("bad_request", "This file can't be shared", null)
            return
        }
        val send = Intent(Intent.ACTION_SEND).apply {
            // Saved clips are M4A; any other song / video (⋮ → Share) says its own type.
            type = (if (uri.scheme == "content") context.contentResolver.getType(uri) else null) ?: "audio/mp4"
            putExtra(Intent.EXTRA_STREAM, uri)
            if (title.isNotEmpty()) putExtra(Intent.EXTRA_TITLE, title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (whatsapp) {
            for (pkg in WHATSAPP) {
                try {
                    screen.startActivity(Intent(send).setPackage(pkg))
                    result.success(null)
                    return
                } catch (e: ActivityNotFoundException) {
                    // try the next one
                }
            }
            result.error("no_whatsapp", "WhatsApp is not installed", null)
            return
        }
        try {
            screen.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("no_app", "No app can receive this file", null)
        }
    }

    private fun shareText(call: MethodCall, result: MethodChannel.Result) {
        val text = call.argument<String>("text") ?: ""
        val screen = activity
        if (text.isEmpty() || screen == null) {
            result.error("bad_request", "Nothing to share", null)
            return
        }
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, text)
        }
        try {
            screen.startActivity(Intent.createChooser(send, null))
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("no_app", "No app can receive this text", null)
        }
    }

    companion object {
        private val WHATSAPP = listOf("com.whatsapp", "com.whatsapp.w4b")
    }
}
