package com.alera.payloadextraction

import android.util.Log
import com.alera.payloadextraction.database.VitalRepository
import com.alera.payloadextraction.database.VitalRepository.SaveResult
import com.google.android.gms.wearable.MessageEvent
import com.google.android.gms.wearable.WearableListenerService
import kotlinx.coroutines.runBlocking
import org.json.JSONObject

class PhonePayloadReceiverService : WearableListenerService() {

    override fun onMessageReceived(event: MessageEvent) {

        val json = event.data.toString(Charsets.UTF_8)

        val type = runCatching {
            JSONObject(json).optString("event_type")
        }.getOrNull() ?: return

        val expectedPath = when (type) {

            "heart_rate" -> "/alera/heart-rate"

            "spo2" -> "/alera/spo2"

            else -> {
                PayloadEventBridge.sendPayload(json)
                return
            }
        }

        if (event.path != expectedPath) return

        val result = runBlocking {
            VitalRepository.savePayload(
                applicationContext,
                json
            )
        }
        Log.d(
            "AleraPersistence",
            result.name
        )

        when (result) {
            SaveResult.QUEUED,
            SaveResult.DUPLICATE -> {
                VitalUploadWorker.enqueue(applicationContext)
                PayloadEventBridge.sendLiveVital(json)
            }

            SaveResult.NO_SESSION -> {
                PayloadEventBridge.sendPayload(json)
            }

            SaveResult.CONFLICT,
            SaveResult.STORAGE_ERROR -> return
            else -> {
                PayloadEventBridge.sendLiveVital(json)
            }
        }
    }
}