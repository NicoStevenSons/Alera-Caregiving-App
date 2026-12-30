package com.alera.payloadextraction

import com.alera.payloadextraction.database.VitalDao
import com.alera.payloadextraction.database.VitalEntity
import com.alera.payloadextraction.mapper.VitalFreshnessPolicy
import java.time.format.DateTimeParseException
import android.content.Context
import androidx.work.*
import com.alera.payloadextraction.database.VitalDatabase
import com.alera.payloadextraction.session.MonitoringSession
import com.alera.payloadextraction.session.MonitoringSessionStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import org.json.JSONException
import org.json.JSONObject
import java.io.IOException
import java.net.URI
import javax.net.ssl.HttpsURLConnection

class VitalUploadWorker(
    context: Context,
    params: WorkerParameters
) : CoroutineWorker(context, params) {

    companion object {

        fun enqueue(context: Context) {

            val request =
                OneTimeWorkRequestBuilder<VitalUploadWorker>()
                    .setConstraints(
                        Constraints.Builder()
                            .setRequiredNetworkType(
                                NetworkType.CONNECTED
                            )
                            .build()
                    )
                    .build()

            WorkManager.getInstance(context)
                .enqueueUniqueWork(
                    "alera-vital-upload",
                    ExistingWorkPolicy.APPEND_OR_REPLACE,
                    request
                )
        }
    }

    override suspend fun doWork(): Result =
        withContext(Dispatchers.IO) {

            val dao = VitalDatabase
                .getInstance(applicationContext)
                .vitalDao()

            val initial =
                MonitoringSessionStore.read(applicationContext)
                    ?: return@withContext Result.success()

            val patient = initial.patientId

            while (true) {

                ensureActive()

                
                val row = dao.getOldestPending(patient)
                    ?: break

                
                val current =
                    MonitoringSessionStore.read(applicationContext)
                        ?: break

                if (
                    current.patientId != patient ||
                    current.accessToken != initial.accessToken ||
                    current.baseUrl != initial.baseUrl
                ) break

                
                val owner = try {
                    JSONObject(row.payloadJson)
                        .optString("patient_id")
                } catch (_: JSONException) {
                    null
                }

                if (owner != patient) {

                    dao.moveToDeadLetter(
                        row.id,
                        patient,
                        "Invalid patient or JSON"
                    )

                    continue
                }

                
                val code = try {

                    post(current, row.payloadJson)

                } catch (_: IOException) {

                    dao.updateTemporaryFailure(
                        row.id,
                        patient,
                        "Network error"
                    )

                    return@withContext Result.retry()
                }

                when (code) {

                    
                    in 200..299 -> {

                        dao.deleteById(
                            row.id,
                            patient
                        )
                    }

                    //validation rejection ouchiee
                    422 -> {

                        dao.recordValidationFailure(
                            row.id,
                            patient,
                            "HTTP 422"
                        )

                        if (row.retryCount < 2) {
                            return@withContext Result.retry()
                        }
                    }

                    //HTTPerrors
                    else -> {

                        dao.updateTemporaryFailure(
                            row.id,
                            patient,
                            "HTTP $code"
                        )

                        //preserve 
                        if (code == 401 || code == 403) {
                            break
                        }

                        return@withContext Result.retry()
                    }
                }
            }

            Result.success()
        }


    private fun post(
        session: MonitoringSession,
        json: String
    ): Int {

        val url = URI.create(
            "${session.baseUrl}/api/v1/health-events"
        ).toURL()

        val conn =
            url.openConnection() as HttpsURLConnection

        try {

            conn.requestMethod = "POST"

            conn.instanceFollowRedirects = false

            conn.connectTimeout = 15_000
            conn.readTimeout = 15_000

            conn.doOutput = true

            conn.setRequestProperty(
                "Authorization",
                "Bearer ${session.accessToken}"
            )

            conn.setRequestProperty(
                "Content-Type",
                "application/json"
            )

            conn.outputStream.use {
                it.write(json.toByteArray(Charsets.UTF_8))
            }

            return conn.responseCode

        } finally {

            conn.disconnect()
        }
    }


    private suspend fun prepareUploadPayload(
        dao: VitalDao,
        row: VitalEntity
    ): String? {

        
        row.uploadPayloadJson?.let {
            return it
        }

        val prepared = try {

            VitalFreshnessPolicy.preparePayload(
                payloadJson = row.payloadJson,
                recordedAt = row.recordedAt
            )

        } catch (_: JSONException) {

            dao.moveToDeadLetter(
                row.id,
                row.patientId,
                "Invalid measurement JSON"
            )

            return null

        } catch (_: DateTimeParseException) {

            dao.moveToDeadLetter(
                row.id,
                row.patientId,
                "Invalid measurement timestamp"
            )

            return null

        } catch (_: IllegalArgumentException) {

            dao.moveToDeadLetter(
                row.id,
                row.patientId,
                "Measurement timestamp mismatch"
            )

            return null
        }


        //persist before performing HTTP request
        dao.saveUploadPayloadIfAbsent(
            id = row.id,
            patientId = row.patientId,
            json = prepared
        )


        //use the authoritative stored payload
        return dao.getUploadPayload(
            id = row.id,
            patientId = row.patientId
        )
    }
}