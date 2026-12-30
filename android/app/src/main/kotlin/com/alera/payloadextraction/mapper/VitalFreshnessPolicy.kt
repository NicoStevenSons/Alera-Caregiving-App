package com.alera.payloadextraction.mapper

import org.json.JSONObject
import java.time.Duration
import java.time.Instant

object VitalFreshnessPolicy {
   
    private val REALTIME_WINDOW =
        Duration.ofMinutes(5)

    const val REALTIME = "VALID_REALTIME"
    const val DELAYED = "DELAYED_USABLE"


    fun classify(
        recordedAt: Instant,
        now: Instant = Instant.now()
    ): String {

        val age = Duration.between(
            recordedAt,
            now
        )

        return when {
            age.isNegative -> DELAYED
            age > REALTIME_WINDOW -> DELAYED
            else -> REALTIME
        }
    }



    fun preparePayload(
        payloadJson: String,
        recordedAt: String,
        now: Instant = Instant.now()
    ): String {

        val body = JSONObject(payloadJson)
        val measurementTime =
            Instant.parse(recordedAt)
        val payloadTime =
            Instant.parse(
                body.getString("recorded_at")
            )

        require(measurementTime == payloadTime) {
            "Measurement timestamp mismatch"
        }

        val classification = classify(
            recordedAt = measurementTime,
            now = now
        )

        body.put(
            "validation_status",
            classification
        )

        when (classification) {
            REALTIME -> {

                body.put(
                    "validation_reason",
                    JSONObject.NULL
                )
            }

            DELAYED -> {
                val reason =
                    if (measurementTime.isAfter(now)) {

                        "Measurement timestamp is ahead of device clock"

                    } else {

                        "Measurement exceeded the freshness window"
                    }

                body.put(
                    "validation_reason",
                    reason
                )
            }
        }
        return body.toString()
    }
}