package com.alera.payloadextraction.mapper

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.Instant

class VitalFreshnessPolicyTest {

    private val now =
        Instant.parse("2026-06-15T12:00:00Z")


    @Test
    fun currentMeasurementIsRealtime() {

        val result =
            VitalFreshnessPolicy.classify(
                recordedAt = now,
                now = now
            )

        assertEquals(
            "VALID_REALTIME",
            result
        )
    }


    @Test
    fun twoMinuteOldMeasurementIsRealtime() {

        val result =
            VitalFreshnessPolicy.classify(
                recordedAt = now.minusSeconds(120),
                now = now
            )

        assertEquals(
            "VALID_REALTIME",
            result
        )
    }


    @Test
    fun exactlyFiveMinutesIsRealtime() {

        val result =
            VitalFreshnessPolicy.classify(
                recordedAt = now.minusSeconds(300),
                now = now
            )

        assertEquals(
            "VALID_REALTIME",
            result
        )
    }


    @Test
    fun olderThanFiveMinutesIsDelayed() {

        val result =
            VitalFreshnessPolicy.classify(
                recordedAt = now.minusSeconds(301),
                now = now
            )

        assertEquals(
            "DELAYED_USABLE",
            result
        )
    }


    @Test
    fun fourHourOldMeasurementIsDelayed() {

        val result =
            VitalFreshnessPolicy.classify(
                recordedAt = now.minusSeconds(14400),
                now = now
            )

        assertEquals(
            "DELAYED_USABLE",
            result
        )
    }


    @Test
    fun futureMeasurementIsFlaggedAsDelayed() {

        val result =
            VitalFreshnessPolicy.classify(
                recordedAt = now.plusSeconds(60),
                now = now
            )

        assertEquals(
            "DELAYED_USABLE",
            result
        )
    }
}
