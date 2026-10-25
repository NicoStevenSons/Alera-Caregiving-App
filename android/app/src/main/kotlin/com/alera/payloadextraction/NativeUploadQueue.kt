package com.alera.payloadextraction

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.util.Log
import java.time.Instant

object NativeUploadQueue {

    private const val TAG =
        "AleraNativeQueue"

    private const val DATABASE_NAME =
        "alera_local.db"

    private const val TABLE_NAME =
        "upload_queue"

    fun enqueue(
        context: Context,
        metricType: String,
        payloadJson: String,
        queueStatus: String = "PENDING",
        lastError: String? = null
    ): Long? {

        val databaseFile =
            context.getDatabasePath(
                DATABASE_NAME
            )

        if (!databaseFile.exists()) {
            Log.e(
                TAG,
                "Upload queue database does not exist"
            )

            return null
        }

        var database:
            SQLiteDatabase? = null

        return try {
            database =
                SQLiteDatabase.openDatabase(
                    databaseFile.absolutePath,
                    null,
                    SQLiteDatabase.OPEN_READWRITE
                )

            val values =
                ContentValues().apply {
                    put(
                        "metric_type",
                        metricType
                    )

                    put(
                        "payload_json",
                        payloadJson
                    )

                    put(
                        "created_at",
                        Instant.now().toString()
                    )

                    put(
                        "retry_count",
                        0
                    )

                    put(
                        "queue_status",
                        queueStatus
                    )

                    if (lastError != null) {
                        put(
                            "last_error",
                            lastError
                        )
                    } else {
                        putNull(
                            "last_error"
                        )
                    }
                }

            val id =
                database.insertOrThrow(
                    TABLE_NAME,
                    null,
                    values
                )

            Log.d(
                TAG,
                "Native queue insert succeeded: " +
                    "id=$id, metric=$metricType, " +
                    "status=$queueStatus"
            )

            id

        } catch (exception: Exception) {

            Log.e(
                TAG,
                "Native queue insert failed: " +
                    "metric=$metricType",
                exception
            )

            null

        } finally {
            database?.close()
        }
    }
}