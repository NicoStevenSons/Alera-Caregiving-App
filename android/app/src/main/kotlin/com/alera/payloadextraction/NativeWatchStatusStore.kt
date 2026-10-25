package com.alera.payloadextraction

import android.content.Context
import android.util.Log

object NativeWatchStatusStore {

    private const val TAG =
        "AleraWatchStatus"

    private const val PREFERENCES_NAME =
        "alera_native_watch_status"

    private const val KEY_LATEST_PAYLOAD =
        "latest_payload"

    fun save(
        context: Context,
        payloadJson: String
    ) {
        context
            .getSharedPreferences(
                PREFERENCES_NAME,
                Context.MODE_PRIVATE
            )
            .edit()
            .putString(
                KEY_LATEST_PAYLOAD,
                payloadJson
            )
            .apply()

        Log.d(
            TAG,
            "Latest watch status persisted"
        )
    }

    fun read(
        context: Context
    ): String? {
        return context
            .getSharedPreferences(
                PREFERENCES_NAME,
                Context.MODE_PRIVATE
            )
            .getString(
                KEY_LATEST_PAYLOAD,
                null
            )
            ?.takeIf {
                it.isNotBlank()
            }
    }

    fun clear(
        context: Context
    ) {
        context
            .getSharedPreferences(
                PREFERENCES_NAME,
                Context.MODE_PRIVATE
            )
            .edit()
            .remove(
                KEY_LATEST_PAYLOAD
            )
            .apply()
    }
}