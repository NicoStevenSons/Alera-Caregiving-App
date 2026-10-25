package com.alera.payloadextraction

import android.content.Context

object MonitoringSessionStore {

    private const val PREFERENCES_NAME =
        "alera_native_monitoring"

    private const val KEY_PATIENT_ID =
        "patient_id"

    fun savePatientId(
        context: Context,
        patientId: String
    ) {
        context
            .getSharedPreferences(
                PREFERENCES_NAME,
                Context.MODE_PRIVATE
            )
            .edit()
            .putString(
                KEY_PATIENT_ID,
                patientId
            )
            .apply()
    }

    fun getPatientId(
        context: Context
    ): String? {
        return context
            .getSharedPreferences(
                PREFERENCES_NAME,
                Context.MODE_PRIVATE
            )
            .getString(
                KEY_PATIENT_ID,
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
                KEY_PATIENT_ID
            )
            .apply()
    }
}