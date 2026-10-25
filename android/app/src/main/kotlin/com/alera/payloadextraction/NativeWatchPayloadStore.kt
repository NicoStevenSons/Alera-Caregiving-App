package com.alera.payloadextraction

import android.content.Context
import android.util.Log
import org.json.JSONObject
import java.time.Instant
import java.time.OffsetDateTime

object NativeWatchPayloadStore {

    private const val TAG =
        "AleraWatchPersistence"

    fun persist(
        context: Context,
        payloadJson: String
    ) {
        val patientId =
            MonitoringSessionStore.getPatientId(
                context
            )

        if (patientId == null) {
            Log.w(
                TAG,
                "Watch payload ignored: no patient session"
            )
            return
        }

        try {
            val payload =
                JSONObject(payloadJson)

            when (
                payload.optString(
                    "event_type"
                )
            ) {
                "heart_rate" ->
                    persistHeartRate(
                        context,
                        patientId,
                        payload
                    )

                "spo2" ->
                    persistSpO2(
                        context,
                        patientId,
                        payload
                    )

                "device_status" ->
                    NativeWatchStatusStore.save(
                    context,
                    payload.toString()
                    )

                else -> Unit
            }

        } catch (exception: Exception) {
            Log.e(
                TAG,
                "Could not persist watch payload",
                exception
            )
        }
    }

    private fun persistHeartRate(
        context: Context,
        patientId: String,
        raw: JSONObject
    ) {
        val bpm =
            raw.optInt(
                "heart_rate_bpm",
                -1
            )

        val status =
            raw.optInt(
                "status",
                Int.MIN_VALUE
            )

        val measuredAt =
            raw.optString(
                "measured_at"
            )
                .takeIf {
                    it.isNotBlank()
                }

        if (
            bpm <= 0 ||
            status != 1 ||
            measuredAt == null
        ) {
            Log.d(
                TAG,
                "Heart-rate reading not queued: " +
                    "invalid or still measuring"
            )
            return
        }

        val timestamp =
            parseTimestamp(
                measuredAt
            ) ?: run {
                Log.w(
                    TAG,
                    "Heart-rate reading ignored: " +
                        "invalid timestamp"
                )
                return
            }

        val backendPayload =
            JSONObject().apply {
                put(
                    "patient_id",
                    patientId
                )

                put(
                    "external_event_id",
                    createExternalEventId(
                        "watch-hr",
                        timestamp
                    )
                )

                put(
                    "metric_type",
                    "HEART_RATE"
                )

                put(
                    "numeric_value",
                    bpm
                )

                put(
                    "text_value",
                    JSONObject.NULL
                )

                put(
                    "boolean_value",
                    JSONObject.NULL
                )

                put(
                    "metric_unit",
                    "bpm"
                )

                put(
                    "recorded_at",
                    timestamp.toString()
                )

                put(
                    "validation_status",
                    "VALID_REALTIME"
                )

                put(
                    "validation_reason",
                    JSONObject.NULL
                )

                put(
                    "raw_payload",
                    raw
                )
            }

        NativeUploadQueue.enqueue(
            context = context,
            metricType = "HEART_RATE",
            payloadJson =
                backendPayload.toString()
        )
    }

    private fun persistSpO2(
        context: Context,
        patientId: String,
        raw: JSONObject
    ) {
        val percent =
            raw.optDouble(
                "spo2_percent",
                -1.0
            )

        val status =
            raw.optInt(
                "status",
                Int.MIN_VALUE
            )

        val measuredAt =
            raw.optString(
                "measured_at"
            )
                .takeIf {
                    it.isNotBlank()
                }

        if (
            percent <= 0 ||
            measuredAt == null ||
            status != 2
        ) {
            NativeUploadQueue.enqueue(
                context = context,
                metricType = "SPO2",
                payloadJson =
                    raw.toString(),
                queueStatus =
                    "FAILED_MEASUREMENT",
                lastError =
                    "SpO2 measurement failed or incomplete. " +
                        "status=$status"
            )

            Log.d(
                TAG,
                "Failed SpO2 measurement persisted locally"
            )

            return
        }

        val timestamp =
            parseTimestamp(
                measuredAt
            ) ?: run {
                Log.w(
                    TAG,
                    "SpO2 reading ignored: invalid timestamp"
                )
                return
            }

        val backendPayload =
            JSONObject().apply {
                put(
                    "patient_id",
                    patientId
                )

                put(
                    "external_event_id",
                    createExternalEventId(
                        "watch-spo2",
                        timestamp
                    )
                )

                put(
                    "metric_type",
                    "SPO2"
                )

                put(
                    "numeric_value",
                    percent
                )

                put(
                    "text_value",
                    JSONObject.NULL
                )

                put(
                    "boolean_value",
                    JSONObject.NULL
                )

                put(
                    "metric_unit",
                    "percent"
                )

                put(
                    "recorded_at",
                    timestamp.toString()
                )

                put(
                    "validation_status",
                    "VALID_REALTIME"
                )

                put(
                    "validation_reason",
                    JSONObject.NULL
                )

                put(
                    "raw_payload",
                    raw
                )
            }

        NativeUploadQueue.enqueue(
            context = context,
            metricType = "SPO2",
            payloadJson =
                backendPayload.toString()
        )
    }

    private fun parseTimestamp(
        value: String
    ): Instant? {
        return try {
            Instant.parse(value)
        } catch (_: Exception) {
            try {
                OffsetDateTime
                    .parse(value)
                    .toInstant()
            } catch (_: Exception) {
                null
            }
        }
    }

    private fun createExternalEventId(
        prefix: String,
        timestamp: Instant
    ): String {
        val formatted =
            timestamp
                .toString()
                .replace("-", "")
                .replace(":", "")
                .replace(".", "")

        return "$prefix-$formatted"
    }
}