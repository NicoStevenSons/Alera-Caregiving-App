package com.alera.payloadextraction.database

import androidx.room.Entity
import androidx.room.Index
import androidx.room.PrimaryKey

@Entity(
    tableName = "vital_queue",
    indices = [
        Index(
            value = ["externalEventId"],
            unique = true
        ),
        Index(
            value = ["patientId", "queueStatus", "id"]
        )
    ]
)
data class VitalEntity(

    @PrimaryKey(autoGenerate = true)
    val id: Long = 0,

    val externalEventId: String,

    val patientId: String,

    val metricType: String,
    
    //Original 
    val payloadJson: String,

    val recordedAt: String,

    val queueStatus: String = "PENDING",

    val retryCount: Int = 0,

    val lastError: String? = null,

    val createdAt: Long = System.currentTimeMillis(),

    val uploadPayloadJson: String? = null

)