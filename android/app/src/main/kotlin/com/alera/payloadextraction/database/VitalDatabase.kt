package com.alera.payloadextraction.database

import android.content.Context
import androidx.room.Database
import androidx.room.Room
import androidx.room.RoomDatabase

@Database(
    entities = [VitalEntity::class],
    version = 1,
    exportSchema = false
)
abstract class VitalDatabase : RoomDatabase() {

    abstract fun vitalDao(): VitalDao

    companion object {

        private const val DATABASE_NAME =
            "alera_vitals.db"

        @Volatile
        private var INSTANCE: VitalDatabase? = null

        fun getInstance(
            context: Context
        ): VitalDatabase {

            return INSTANCE ?: synchronized(this) {

                INSTANCE ?: Room.databaseBuilder(
                    context.applicationContext,
                    VitalDatabase::class.java,
                    DATABASE_NAME
                )
                    .build()
                    .also { database ->
                        INSTANCE = database
                    }
            }
        }
    }
}