package com.micbol.player

import android.app.Activity
import android.app.PictureInPictureParams
import android.content.Context
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.media.AudioManager
import android.os.Build
import android.provider.Settings
import android.util.Rational
import android.view.WindowManager
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * What the video screen needs from Android (S4). No permission is needed for any of it:
 * - brightness of THIS app's window only (the phone's own setting is never changed),
 * - media volume (the same as pressing the volume keys),
 * - picture-in-picture (small floating window, Android 8+).
 * Channel "com.micbol.player/video_window"; event channel "video_window_events" sends true/false when the
 * small window opens/closes.
 */
class VideoWindow(private val context: Context) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private var activity: Activity? = null
    private var sink: EventChannel.EventSink? = null
    private var autoPip = false
    private var aspect = Rational(16, 9)

    private val audio: AudioManager
        get() = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager

    fun attach(screen: Activity) {
        activity = screen
    }

    fun detach(screen: Activity) {
        if (activity === screen) activity = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getBrightness" -> result.success(brightness())
                "setBrightness" -> {
                    setBrightness(call.argument<Double>("value"))
                    result.success(null)
                }
                "getVolume" -> result.success(
                    mapOf(
                        "current" to audio.getStreamVolume(AudioManager.STREAM_MUSIC),
                        "max" to audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC),
                    ),
                )
                "setVolume" -> {
                    val index = call.argument<Int>("index") ?: 0
                    val max = audio.getStreamMaxVolume(AudioManager.STREAM_MUSIC)
                    audio.setStreamVolume(AudioManager.STREAM_MUSIC, index.coerceIn(0, max), 0)
                    result.success(null)
                }
                "setKeepScreenOn" -> {
                    // While a file is saved: the phone doesn't lock and stop the work.
                    val window = activity?.window
                    if (call.argument<Boolean>("on") == true) {
                        window?.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    } else {
                        window?.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "setRotation" -> {
                    // "sensor": the screen turns to BOTH sides even when the phone's auto-rotate is off (Flutter's own
                    // call follows the phone's setting, so only one side worked).
                    activity?.requestedOrientation = when (call.argument<String>("mode")) {
                        "landscape" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                        "portrait" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_PORTRAIT
                        "upright" -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                        else -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                    }
                    result.success(null)
                }
                "pipSupported" -> result.success(pipSupported())
                "enterPip" -> result.success(enterPip(call.argument<Int>("width"), call.argument<Int>("height")))
                "setAutoPip" -> {
                    setAutoPip(call.argument<Boolean>("enabled") ?: false, call.argument<Int>("width"), call.argument<Int>("height"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: Exception) {
            // Some phones refuse a window change (e.g. a call is on screen): report it, never crash.
            result.error("window_failed", e.javaClass.simpleName, null)
        }
    }

    /** 0.0–1.0. When the app follows the phone's brightness, reads the phone's value (allowed without permission). */
    private fun brightness(): Double {
        val own = activity?.window?.attributes?.screenBrightness ?: -1f
        if (own >= 0f) return own.toDouble()
        return try {
            Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS) / 255.0
        } catch (e: Settings.SettingNotFoundException) {
            0.5
        }
    }

    /** null = follow the phone again (used when the video screen closes). */
    private fun setBrightness(value: Double?) {
        val window = activity?.window ?: return
        val params = window.attributes
        params.screenBrightness = value?.toFloat()?.coerceIn(0.01f, 1f)
            ?: WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
        window.attributes = params
    }

    private fun pipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    /** Android only accepts shapes between 1:2.39 and 2.39:1. */
    private fun rational(width: Int?, height: Int?): Rational {
        val w = width ?: 0
        val h = height ?: 0
        if (w <= 0 || h <= 0) return Rational(16, 9)
        val ratio = w.toDouble() / h
        return when {
            ratio > 2.39 -> Rational(239, 100)
            ratio < 1 / 2.39 -> Rational(100, 239)
            else -> Rational(w, h)
        }
    }

    private fun enterPip(width: Int?, height: Int?): Boolean {
        if (!pipSupported()) return false
        val screen = activity ?: return false
        aspect = rational(width, height)
        return screen.enterPictureInPictureMode(params())
    }

    /** While a video plays: going Home turns it into the small window by itself. */
    private fun setAutoPip(enabled: Boolean, width: Int?, height: Int?) {
        autoPip = enabled
        aspect = rational(width, height)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && pipSupported()) {
            activity?.setPictureInPictureParams(params())
        }
    }

    private fun params(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder().setAspectRatio(aspect)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) builder.setAutoEnterEnabled(autoPip)
        return builder.build()
    }

    /** Android 8–11 have no automatic mode: MainActivity calls this when the person leaves with Home. */
    fun onUserLeaveHint() {
        if (!autoPip || Build.VERSION.SDK_INT >= Build.VERSION_CODES.S || !pipSupported()) return
        try {
            activity?.enterPictureInPictureMode(params())
        } catch (e: IllegalStateException) {
            // the screen is already going away
        }
    }

    fun onPipChanged(inPip: Boolean) {
        sink?.success(inPip)
    }
}
