package com.alera.payloadextraction.session

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

import org.json.JSONObject

import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore

import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

object MonitoringSessionStore {

    private const val PROVIDER = "AndroidKeyStore"

    private const val ALIAS = "alera.monitoring.v1"

    private const val MODE = "AES/GCM/NoPadding"

    private val mutex = Mutex()


 
    private suspend fun <T> locked(
        context: Context,
        block: (AtomicFile) -> T
    ): T = mutex.withLock {

        withContext(Dispatchers.IO) {

            val dir =
                context.applicationContext.noBackupFilesDir

            block(
                AtomicFile(
                    File(dir, "monitoring.v1")
                )
            )
        }
    }



    private fun keys() =
        KeyStore.getInstance(PROVIDER).apply {
            load(null)
        }



    private fun newKey(): SecretKey {

        val purposes =
            KeyProperties.PURPOSE_ENCRYPT or
            KeyProperties.PURPOSE_DECRYPT

        val spec =
            KeyGenParameterSpec.Builder(
                ALIAS,
                purposes
            )
                .setBlockModes(
                    KeyProperties.BLOCK_MODE_GCM
                )
                .setEncryptionPaddings(
                    KeyProperties.ENCRYPTION_PADDING_NONE
                )
                .setKeySize(256)
                .setUserAuthenticationRequired(false)
                .build()

        return KeyGenerator
            .getInstance("AES", PROVIDER)
            .run {
                init(spec)
                generateKey()
            }
    }



    suspend fun save(
        context: Context,
        session: MonitoringSession
    ) = locked(context) { file ->

        val key =
            keys().getKey(ALIAS, null) as? SecretKey
                ?: newKey()

        val cipher = Cipher.getInstance(MODE)

        cipher.init(
            Cipher.ENCRYPT_MODE,
            key
        )

        val json = JSONObject()
            .put("patientId", session.patientId)
            .put("accessToken", session.accessToken)
            .put("baseUrl", session.baseUrl)

        val iv = cipher.iv

        check(iv.size == 12)

        val bytes =
            iv + cipher.doFinal(
                json.toString().toByteArray()
            )

        val stream = file.startWrite()

        try {

            stream.write(bytes)

            file.finishWrite(stream)

        } catch (e: Exception) {

            file.failWrite(stream)

            throw e
        }

        check(
            file.readFully().contentEquals(bytes)
        )
    }



    suspend fun read(
        context: Context
    ): MonitoringSession? = locked(context) { file ->

        val bytes = try {

            file.readFully()

        } catch (_: FileNotFoundException) {

            return@locked null
        }

        val key =
            keys().getKey(ALIAS, null) as? SecretKey
                ?: return@locked null

        check(bytes.size > 28)

        val cipher = Cipher.getInstance(MODE)

        cipher.init(
            Cipher.DECRYPT_MODE,
            key,
            GCMParameterSpec(
                128,
                bytes,
                0,
                12
            )
        )

        val json = JSONObject(
            String(
                cipher.doFinal(
                    bytes,
                    12,
                    bytes.size - 12
                ),
                Charsets.UTF_8
            )
        )

        MonitoringSession(
            json.getString("patientId"),
            json.getString("accessToken"),
            json.getString("baseUrl")
        )
    }


    //remove session during logout
    suspend fun clear(
        context: Context
    ) = locked(context) { file ->

        try {

            val store = keys()

            if (store.containsAlias(ALIAS)) {
                store.deleteEntry(ALIAS)
            }

        } finally {

            file.delete()
        }
    }
}