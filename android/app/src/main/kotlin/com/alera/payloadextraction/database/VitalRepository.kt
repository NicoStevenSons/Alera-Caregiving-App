package com.alera.payloadextraction.database

import android.content.Context
import androidx.room.withTransaction
import com.alera.payloadextraction.mapper.VitalPayloadMapper
import com.alera.payloadextraction.session.MonitoringSessionStore
import kotlinx.coroutines.CancellationException

object VitalRepository {

    enum class SaveResult {
        QUEUED,
        FAILED_MEASUREMENT_SAVED,
        DUPLICATE,
        CONFLICT,
        IGNORED,
        NO_SESSION,
        STORAGE_ERROR
    }


    
    suspend fun savePayload(
        context: Context,
        payloadJson: String
    ): SaveResult {

        val app = context.applicationContext

        try {

            
            val session = MonitoringSessionStore.read(app)
                ?: return SaveResult.NO_SESSION


            
            val vital = VitalPayloadMapper.map(
                session.patientId,
                payloadJson
            ) ?: return SaveResult.IGNORED


            
            val db = VitalDatabase.getInstance(app)


            
            return db.withTransaction {

                insertOrCompare(
                    db.vitalDao(),
                    vital
                )
            }

        } catch (e: CancellationException) {

            throw e

        } catch (_: Exception) {

            return SaveResult.STORAGE_ERROR
        }
    }


   
    internal suspend fun insertOrCompare(
        dao: VitalDao,
        vital: VitalEntity
    ): SaveResult {

        val rowId = dao.insert(vital)


        
        if (rowId != -1L) {

            return when (vital.queueStatus) {

                "PENDING" ->
                    SaveResult.QUEUED

                "FAILED_MEASUREMENT" ->
                    SaveResult.FAILED_MEASUREMENT_SAVED

                else ->
                    error("Unexpected queue status")
            }
        }


        
        val existing = dao.getByExternalEventId(
            vital.externalEventId,
            vital.patientId
        ) ?: return SaveResult.CONFLICT


        
        return if (
            existing.payloadJson == vital.payloadJson
        ) {

            SaveResult.DUPLICATE

        } else {

            SaveResult.CONFLICT
        }
    }
}