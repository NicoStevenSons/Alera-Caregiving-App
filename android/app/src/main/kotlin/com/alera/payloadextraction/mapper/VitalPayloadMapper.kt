package com.alera.payloadextraction.mapper

import com.alera.payloadextraction.database.VitalEntity
import org.json.JSONException
import org.json.JSONObject
import java.time.OffsetDateTime
import java.time.format.DateTimeParseException
import java.util.UUID
import kotlin.math.roundToInt

object VitalPayloadMapper {

    fun map(
        patientId: String,
        payloadJson: String
    ): VitalEntity? {


        val patient = try {
            UUID.fromString(patientId).toString()
        } catch (_: IllegalArgumentException) {
            return null
        }

        if (!patient.equals(patientId, ignoreCase = true)) {
            return null
        }


        val raw = try {
            JSONObject(payloadJson)
        } catch (_: JSONException) {
            return null
        }

        
        val isHr = when (raw.opt("event_type")) {
            "heart_rate" -> true
            "spo2" -> false
            else -> return null
        }

    
        val measuredAt =
            raw.opt("measured_at") as? String
                ?: return null

        val recordedAt = try {
            OffsetDateTime.parse(measuredAt)
                .toInstant()
                .toString()
        } catch (_: DateTimeParseException) {
            return null
        }


        val status =
            (raw.opt("status") as? Number)?.toDouble()
                ?: return null

        val metric =
            if (isHr) "HEART_RATE" else "SPO2"

        //stable event identifier
        val eventId =
            "watch-$patient-$metric-$recordedAt"

        //save thge failed SpO2
        if (!isHr && status in listOf(-4.0, -5.0, -6.0)) {

            return VitalEntity(
                externalEventId = "$eventId-failed",
                patientId = patient,
                metricType = metric,
                payloadJson = raw.toString(),
                recordedAt = recordedAt,
                queueStatus = "FAILED_MEASUREMENT",
                lastError = "SpO2 status ${status.toInt()}"
            )
        }

        //tig validate successful measurement status
        val successCode = if (isHr) 1.0 else 2.0

        if (status != successCode) return null

        //kani mo extract measurement value
        val key =
            if (isHr) "heart_rate_bpm" else "spo2_percent"

        val value =
            (raw.opt(key) as? Number)?.toDouble()
                ?: return null

        //Rejectitons char
        if (
            !value.isFinite() ||
            value <= 0 ||
            (!isHr && value > 100)
        ) {
            return null
        }

        //match the existing Flutter measurement formatting
        val reading: Number =
            if (isHr) value.roundToInt() else value

        if (reading.toDouble() <= 0) return null

        //FastAPI
        val body = JSONObject()
            .put("patient_id", patient)
            .put("external_event_id", eventId)
            .put("metric_type", metric)
            .put("numeric_value", reading)
            .put("metric_unit", if (isHr) "bpm" else "percent")
            .put("text_value", JSONObject.NULL)
            .put("boolean_value", JSONObject.NULL)
            .put("recorded_at", recordedAt)
            .put("validation_status", "VALID_REALTIME")
            .put("validation_reason", JSONObject.NULL)
            .put("raw_payload", raw)


        return VitalEntity(
            externalEventId = eventId,
            patientId = patient,
            metricType = metric,
            payloadJson = body.toString(),
            recordedAt = recordedAt
        )
    }
}