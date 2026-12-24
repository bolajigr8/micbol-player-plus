package com.micbol.player

import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger

/**
 * Google Play edition (D-40): there is NO downloader here. The "plus" edition has its own PlusFeatures with the same
 * two calls (android/app/src/plus/kotlin/…). MainActivity calls these in both editions.
 */
object PlusFeatures {
    @Suppress("UNUSED_PARAMETER")
    fun register(messenger: BinaryMessenger, context: Context, events: JobEvents) = Unit

    /** True when the intent was a shared link the downloader took. Never in this edition. */
    @Suppress("UNUSED_PARAMETER")
    fun handleIntent(intent: Intent?): Boolean = false
}
