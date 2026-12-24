package com.micbol.player

import android.content.Intent
import android.content.res.Configuration
import android.os.Bundle
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Wires the native helpers to Dart. Each helper has one channel and one Dart wrapper (lib/core/platform/).
 *
 * AudioServiceActivity (S3) shares one Flutter engine with the background music service, so the engine can outlive
 * this screen (music keeps playing after Back). The helpers are therefore registered ONCE per engine — registering
 * them again for a new screen would cut running jobs off from their progress messages. Only the file picker and the
 * video window need the current screen, which is handed over in [configureFlutterEngine] / [cleanUpFlutterEngine].
 */
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // First screen, or a new engine (rare: the old one was destroyed) → register on this engine.
        val helpers = registered?.takeIf { it.engine === flutterEngine } ?: register(flutterEngine)
        registered = helpers
        helpers.picker.attach(this)
        helpers.window.attach(this)
        helpers.share.attach(this)
        helpers.ringtone.attach(this)
        helpers.deleter.attach(this)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        registered?.picker?.detach(this)
        registered?.window?.detach(this)
        registered?.share?.detach(this)
        registered?.ringtone?.detach(this)
        registered?.deleter?.detach(this)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState) // registers the helpers (configureFlutterEngine)
        // "Open with" / "Share to" that started the app. Not again when Android re-creates the screen.
        if (savedInstanceState == null && !PlusFeatures.handleIntent(intent)) registered?.incoming?.handle(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (!PlusFeatures.handleIntent(intent)) registered?.incoming?.handle(intent)
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        registered?.window?.onUserLeaveHint()
    }

    override fun onPictureInPictureModeChanged(isInPictureInPictureMode: Boolean, newConfig: Configuration) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        registered?.window?.onPipChanged(isInPictureInPictureMode)
    }

    @Deprecated("FlutterActivity is not a ComponentActivity; this is the supported way to get picker results.")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (registered?.picker?.onActivityResult(requestCode, resultCode, data) == true) return
        if (registered?.deleter?.onActivityResult(requestCode, resultCode) == true) return
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    private fun register(engine: FlutterEngine): Helpers {
        val messenger = engine.dartExecutor.binaryMessenger
        val context = applicationContext

        val events = JobEvents()
        EventChannel(messenger, "$PREFIX/jobs").setStreamHandler(events)

        val picker = FilePicker(context)
        MethodChannel(messenger, "$PREFIX/picker").setMethodCallHandler(picker)
        MethodChannel(messenger, "$PREFIX/export").setMethodCallHandler(AudioExporter(context, events))
        MethodChannel(messenger, "$PREFIX/waveform").setMethodCallHandler(WaveformReader(context, events))
        MethodChannel(messenger, "$PREFIX/saver").setMethodCallHandler(MediaSaver(context))
        MethodChannel(messenger, "$PREFIX/save_work").setMethodCallHandler(SaveWork(context))

        val library = MediaLibrary(context)
        MethodChannel(messenger, "$PREFIX/library").setMethodCallHandler(library)
        EventChannel(messenger, "$PREFIX/library_changes").setStreamHandler(library)

        val window = VideoWindow(context)
        MethodChannel(messenger, "$PREFIX/video_window").setMethodCallHandler(window)
        EventChannel(messenger, "$PREFIX/video_window_events").setStreamHandler(window)

        val share = ShareHelper(context)
        MethodChannel(messenger, "$PREFIX/share").setMethodCallHandler(share)

        val ringtone = RingtoneSetter(context)
        MethodChannel(messenger, "$PREFIX/ringtone").setMethodCallHandler(ringtone)

        // ⋮ → Delete (phone test round 1): Android asks the person every time.
        val deleter = MediaDeleter(context)
        MethodChannel(messenger, "$PREFIX/deleter").setMethodCallHandler(deleter)

        // Settings → About shows the version (S7).
        MethodChannel(messenger, "$PREFIX/app").setMethodCallHandler { call, result ->
            when (call.method) {
                "version" -> result.success(versionOf(context))
                "lastExits" -> result.success(AppExits.read(context))
                else -> result.notImplemented()
            }
        }

        // D-40: the downloader in MICBOL Player Plus; nothing in the Google Play edition.
        PlusFeatures.register(messenger, context, events)

        val incoming = IncomingFiles(context)
        EventChannel(messenger, "$PREFIX/incoming").setStreamHandler(incoming)
        return Helpers(engine, picker, window, share, ringtone, incoming, deleter)
    }

    private fun versionOf(context: android.content.Context): String? = try {
        val info = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            context.packageManager.getPackageInfo(context.packageName, android.content.pm.PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            context.packageManager.getPackageInfo(context.packageName, 0)
        }
        info.versionName
    } catch (e: Exception) {
        null
    }

    private class Helpers(
        val engine: FlutterEngine,
        val picker: FilePicker,
        val window: VideoWindow,
        val share: ShareHelper,
        val ringtone: RingtoneSetter,
        val incoming: IncomingFiles,
        val deleter: MediaDeleter,
    )

    companion object {
        const val PREFIX = "com.micbol.player"

        /** Survives screen re-creation, like the shared engine itself. */
        private var registered: Helpers? = null
    }
}
