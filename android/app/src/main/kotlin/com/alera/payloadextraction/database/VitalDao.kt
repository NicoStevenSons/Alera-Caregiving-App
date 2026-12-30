package com.alera.payloadextraction.database


import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query

@Dao
interface VitalDao {

    //insert a new vital reading
    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun insert(
        vital: VitalEntity
    ): Long


    //find an existing measurement
    @Query("""
        SELECT * FROM vital_queue
        WHERE externalEventId = :externalEventId
        AND patientId = :patientId
        LIMIT 1
    """)
    suspend fun getByExternalEventId(
        externalEventId: String,
        patientId: String
    ): VitalEntity?


    //retrieve the oldest pending reading
    @Query("""
        SELECT * FROM vital_queue
        WHERE queueStatus = 'PENDING'
        AND patientId = :patientId
        ORDER BY id ASC
        LIMIT 1
    """)
    suspend fun getOldestPending(
        patientId: String
    ): VitalEntity?


    //count pending readings
    @Query("""
        SELECT COUNT(*) FROM vital_queue
        WHERE queueStatus = 'PENDING'
        AND patientId = :patientId
    """)
    suspend fun getPendingCount(
        patientId: String
    ): Int


    //delete a successfully uploaded reading
    @Query("""
        DELETE FROM vital_queue
        WHERE id = :id
        AND patientId = :patientId
        AND queueStatus = 'PENDING'
    """)
    suspend fun deleteById(
        id: Long,
        patientId: String
    ): Int


    //record a temporary upload failure
    @Query("""
        UPDATE vital_queue
        SET lastError = :error
        WHERE id = :id
        AND patientId = :patientId
        AND queueStatus = 'PENDING'
    """)
    suspend fun updateTemporaryFailure(
        id: Long,
        patientId: String,
        error: String
    ): Int


    //record a backend validation rejection
    @Query("""
        UPDATE vital_queue
        SET retryCount = retryCount + 1,
            lastError = :error,
            queueStatus = CASE
                WHEN retryCount + 1 >= 3
                THEN 'DEAD_LETTER'
                ELSE 'PENDING'
            END
        WHERE id = :id
        AND patientId = :patientId
        AND queueStatus = 'PENDING'
    """)
    suspend fun recordValidationFailure(
        id: Long,
        patientId: String,
        error: String
    ): Int


    //move an unrecoverable record to dead letter
    @Query("""
        UPDATE vital_queue
        SET queueStatus = 'DEAD_LETTER',
            lastError = :error
        WHERE id = :id
        AND patientId = :patientId
        AND queueStatus = 'PENDING'
    """)
    suspend fun moveToDeadLetter(
        id: Long,
        patientId: String,
        error: String
    ): Int


    //count dead-letter records
    @Query("""
        SELECT COUNT(*) FROM vital_queue
        WHERE queueStatus = 'DEAD_LETTER'
        AND patientId = :patientId
    """)
    suspend fun getDeadLetterCount(
        patientId: String
    ): Int


    //save the final upload payload only once
@Query("""
    UPDATE vital_queue
    SET uploadPayloadJson = :json
    WHERE id = :id
    AND patientId = :patientId
    AND queueStatus = 'PENDING'
    AND uploadPayloadJson IS NULL
""")
suspend fun saveUploadPayloadIfAbsent(
    id: Long,
    patientId: String,
    json: String
): Int


//retrieve the previously prepared upload payload
@Query("""
    SELECT uploadPayloadJson
    FROM vital_queue
    WHERE id = :id
    AND patientId = :patientId
    AND queueStatus = 'PENDING'
    LIMIT 1
""")
suspend fun getUploadPayload(
    id: Long,
    patientId: String
): String?
}
