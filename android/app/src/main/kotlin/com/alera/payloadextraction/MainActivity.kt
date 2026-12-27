package com.alera.payloadextraction

import android.os.Bundle
import android.util.Log
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build

import androidx.activity.result.contract.ActivityResultContracts
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.PermissionController
import androidx.health.connect.client.records.SleepSessionRecord
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.StepsRecord
import androidx.lifecycle.lifecycleScope
import androidx.core.content.ContextCompat

import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

import kotlinx.coroutines.launch

import com.alera.payloadextraction.health.StepsDataReader
import com.alera.payloadextraction.health.SleepDataReader
import com.alera.payloadextraction.session.MonitoringSession
import com.alera.payloadextraction.session.MonitoringSessionStore


class MainActivity : FlutterFragmentActivity() {

    companion object {
        private const val PAYLOAD_CHANNEL =
            "com.alera.payloadextraction/payloads"

        private const val WATCH_STATUS_CHANNEL =
            "com.alera.payloadextraction/watch_status"

        private const val HEALTH_REFRESH_CHANNEL =
            "com.alera.payloadextraction/health_refresh"   

        private const val MONITORING_CHANNEL =
            "com.alera.payloadextraction/monitoring"
    }

    private var healthConnectClient: HealthConnectClient? = null
    private var stepsDataReader: StepsDataReader? = null
    private var sleepDataReader: SleepDataReader? = null

    private data class PendingMonitoringStart(val accessToken: String, val patientId: String, val baseUrl: String, val result: MethodChannel.Result)
    private var pendingMonitoringStart: PendingMonitoringStart? = null

    private val healthPermissions = setOf(HealthPermission.getReadPermission(StepsRecord::class),HealthPermission.getReadPermission(SleepSessionRecord::class))

    private val bluetoothConnectPermissionLauncher = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        
         val pending = pendingMonitoringStart
            pendingMonitoringStart = null

             if (granted && pending != null) {
                Log.d(
                    "AleraMonitoringBridge",
                    "Bluetooth connect permission granted"
                )

                try {
                MonitoringServiceBridge.start(
                        applicationContext,
                        pending.accessToken,
                        pending.patientId,
                        pending.baseUrl
                    )

                pending.result.success(true)
            } catch (exception: Exception) {
                Log.e(
                    "AleraMonitoringBridge",
                    "Failed to start monitoring service",
                    exception
                )

                 pending.result.error(
                    "MONITORING_START_FAILED",
                    exception.message,
                    null
                )
            }
        } else {
            Log.w(
                "AleraMonitoringBridge",
                "Bluetooth connect permission denied"
            )

            pending?.result?.success(false)
        }
    }

    private val healthPermissionLauncher = registerForActivityResult(PermissionController.createRequestPermissionResultContract()
    ) { grantedPermissions: Set<String> ->

        Log.d(
            "AleraHealthConnect",
            "Granted permissions: $grantedPermissions"
        )

        val stepsPermission =
            HealthPermission.getReadPermission(
                StepsRecord::class
            )

        val sleepPermission =
            HealthPermission.getReadPermission(
                SleepSessionRecord::class
            )

        val stepsGranted =
            grantedPermissions.contains(
                stepsPermission
            )

        val sleepGranted =
            grantedPermissions.contains(
                sleepPermission
            )

        Log.d(
            "AleraHealthConnect",
            "Steps granted: $stepsGranted, " +
                "Sleep granted: $sleepGranted"
        )

        lifecycleScope.launch {

    if (stepsGranted) {
        try {
            readAndSendTodaySteps()
        } catch (exception: Exception) {
            Log.e(
                "AleraHealthConnect",
                "Initial steps refresh failed",
                exception
            )
        }
    }

    if (sleepGranted) {
        try {
            readAndSendRecentSleep()
        } catch (exception: Exception) {
            Log.e(
                "AleraHealthConnect",
                "Initial sleep refresh failed",
                exception
            )
        }
    }
}

        if (!stepsGranted || !sleepGranted) {
            Log.w(
                "AleraHealthConnect",
                "One or more Health Connect permissions denied"
            )
        }
    }


    override fun onCreate(
    savedInstanceState: Bundle?
) {
    super.onCreate(savedInstanceState)

    val sdkStatus = HealthConnectClient.getSdkStatus(this)

    if (sdkStatus == HealthConnectClient.SDK_AVAILABLE) {
        healthConnectClient =
            HealthConnectClient.getOrCreate(this)

        stepsDataReader =
            StepsDataReader(this)

        sleepDataReader =
            SleepDataReader(this)

        requestHealthPermissions()

        Log.d(
            "AleraHealthConnect",
            "Health Connect available and initialized"
        )
    } else {
        Log.w(
            "AleraHealthConnect",
            "Health Connect unavailable. Continuing without health extraction."
        )
    }
}

    private fun requestHealthPermissions() {

    val client = healthConnectClient ?: run {
        Log.w(
            "AleraHealthConnect",
            "Skipping permission request because Health Connect is unavailable"
        )
        return
    }

    lifecycleScope.launch {
        

        val grantedPermissions =
            client
                .permissionController
                .getGrantedPermissions()

        val stepsPermission =
            HealthPermission.getReadPermission(
                StepsRecord::class
            )

        val sleepPermission =
            HealthPermission.getReadPermission(
                SleepSessionRecord::class
            )

        val stepsGranted =
            grantedPermissions.contains(
                stepsPermission
            )

        val sleepGranted =
            grantedPermissions.contains(
                sleepPermission
            )

        Log.d(
            "AleraHealthConnect",
            "Existing permissions: " +
                "steps=$stepsGranted, " +
                "sleep=$sleepGranted"
        )

        val missingPermissions =
            healthPermissions.filterNot {
                grantedPermissions.contains(it)
            }.toSet()

        if (missingPermissions.isNotEmpty()) {
            healthPermissionLauncher.launch(
                missingPermissions
            )
        }
    }
}

    private suspend fun readAndSendTodaySteps() {
        val reader = stepsDataReader ?: run {
        Log.w(
            "AleraHealthConnect",
            "Steps unavailable because Health Connect is not initialized"
        )
        return
    }
    try {
        val sessions =
            reader.readAllStepSessions()

        Log.d(
            "AleraHealthConnect",
            "Step sessions found: ${sessions.size}"
        )

        sessions.forEach { session ->
            Log.d(
                "AleraHealthConnect",
                "Steps: ${session.stepCount}, " +
                    "start=${session.startTime}, " +
                    "end=${session.endTime}"
            )
        }

        val sessionsJson =
            sessions.joinToString(
                separator = ",",
                prefix = "[",
                postfix = "]"
            ) { session ->
                """
                {
                  "step_count": ${session.stepCount},
                  "start_time": "${session.startTime}",
                  "end_time": "${session.endTime}"
                }
                """.trimIndent()
            }

        val payload =
            """
            {
              "event_type": "steps",
              "sessions": $sessionsJson
            }
            """.trimIndent()

        Log.d(
            "AleraHealthConnect",
            "Steps payload: $payload"
        )

        PayloadEventBridge.sendPayload(
            payload
        )

    } catch (exception: Exception) {

        Log.e(
            "AleraHealthConnect",
            "Failed to read step sessions",
            exception
        )

        throw exception
    }
}

    private suspend fun readAndSendRecentSleep() {
        val reader = sleepDataReader ?: run {
        Log.w(
            "AleraHealthConnect",
            "Sleep unavailable because Health Connect is not initialized"
        )
        return
    }
    try {
        val sessions =
            reader.readRecentSleepSessions()

        Log.d(
            "AleraHealthConnect",
            "Sleep sessions found: ${sessions.size}"
        )

        val sessionsJson =
            sessions.joinToString(
                separator = ",",
                prefix = "[",
                postfix = "]"
            ) { session ->

                val stagesJson =
                    session.stages.joinToString(
                        separator = ",",
                        prefix = "[",
                        postfix = "]"
                    ) { stage ->
                        """
                        {
                          "stage": ${stage.stage},
                          "start_time": "${stage.startTime}",
                          "end_time": "${stage.endTime}"
                        }
                        """.trimIndent()
                    }

                """
                {
                  "start_time": "${session.startTime}",
                  "end_time": "${session.endTime}",
                  "title": ${
                      session.title?.let {
                          "\"$it\""
                      } ?: "null"
                  },
                  "notes": ${
                      session.notes?.let {
                          "\"$it\""
                      } ?: "null"
                  },
                  "stages": $stagesJson
                }
                """.trimIndent()
            }

        val payload =
            """
            {
              "event_type": "sleep",
              "sessions": $sessionsJson
            }
            """.trimIndent()

        Log.d(
            "AleraHealthConnect",
            "Sleep payload: $payload"
        )

        PayloadEventBridge.sendPayload(
            payload
        )

    } catch (exception: Exception) {

        Log.e(
            "AleraHealthConnect",
            "Failed to read sleep sessions",
            exception
        )

        throw exception
    }
}

override fun configureFlutterEngine(
    flutterEngine: FlutterEngine
) {
    super.configureFlutterEngine(
        flutterEngine
    )

    NotificationSoundPreviewBridge(applicationContext).register(flutterEngine)

    EventChannel(
        flutterEngine.dartExecutor.binaryMessenger,
        PAYLOAD_CHANNEL
    ).setStreamHandler(
        object : EventChannel.StreamHandler {

            override fun onListen(
                arguments: Any?,
                events: EventChannel.EventSink?
            ) {
                Log.d(
                    "AleraFlutterBridge",
                    "Flutter started listening"
                )

                PayloadEventBridge.attachSink(events)

                lifecycleScope.launch {

                         val client = healthConnectClient

                        if (client == null) {
                            Log.d(
                                "AleraHealthConnect",
                                "Health Connect unavailable; skipping initial health refresh"
                                )
                    return@launch
                    }

                    val grantedPermissions =
                            client
                            .permissionController
                            .getGrantedPermissions()

                    val stepsPermission =
                        HealthPermission.getReadPermission(
                            StepsRecord::class
                        )

                    val sleepPermission =
                        HealthPermission.getReadPermission(
                            SleepSessionRecord::class
                        )

                    if (
                        stepsPermission in grantedPermissions
                    ) {
                        Log.d(
                            "AleraHealthConnect",
                            "Flutter listener ready - refreshing steps"
                        )

                        try {
                                readAndSendTodaySteps()
                                    } catch (exception: Exception) {
                                Log.e(
                                    "AleraHealthConnect",
                                    "Flutter listener steps refresh failed",
                                exception
                                )
                        }
                    }

                    if (
                        sleepPermission in grantedPermissions
                    ) {
                        Log.d(
                            "AleraHealthConnect",
                            "Flutter listener ready - refreshing sleep"
                        )

                        try {
                            readAndSendRecentSleep()
                                } catch (exception: Exception) {
                            Log.e(
                            "AleraHealthConnect",
                            "Flutter listener sleep refresh failed",
                                exception
                            )
                    }
                }
            }
        }

            override fun onCancel(
                arguments: Any?
            ) {
                Log.d(
                    "AleraFlutterBridge",
                    "Flutter stopped listening"
                )

                PayloadEventBridge.attachSink(
                    null
                )
            }
        }
    )

    MethodChannel(
        flutterEngine.dartExecutor.binaryMessenger,
        WATCH_STATUS_CHANNEL
    ).setMethodCallHandler { call, result ->

        when (call.method) {

            "requestWatchStatus" -> {
                val requester =
                    WatchStatusRequester(
                        applicationContext
                    )

                requester.requestStatus()

                result.success(true)
            }

            else -> {
                result.notImplemented()
            }
        }
    }

    MethodChannel(
    flutterEngine.dartExecutor.binaryMessenger,
    HEALTH_REFRESH_CHANNEL
).setMethodCallHandler { call, result ->

    when (call.method) {

        "refreshSteps" -> {
            lifecycleScope.launch {
                try {
                     val client = healthConnectClient

                            if (client == null) {
                                result.error(
                                "HEALTH_CONNECT_UNAVAILABLE",
                                "Health Connect is not available on this device.",
                                null
                            )
                        return@launch
                     }
                    val grantedPermissions =
                        client
                            .permissionController
                            .getGrantedPermissions()

                    val stepsPermission =
                        HealthPermission.getReadPermission(
                            StepsRecord::class
                        )

                    if (
                        !grantedPermissions.contains(
                            stepsPermission
                        )
                    ) {
                        result.error(
                            "STEPS_PERMISSION_MISSING",
                            "Health Connect steps permission is not granted.",
                            null
                        )

                        return@launch
                    }

                    Log.d(
                        "AleraHealthConnect",
                        "Flutter requested steps refresh"
                    )

                    readAndSendTodaySteps()

                    result.success(true)

                } catch (exception: Exception) {

                    Log.e(
                        "AleraHealthConnect",
                        "Steps refresh failed",
                        exception
                    )

                    result.error(
                        "STEPS_REFRESH_FAILED",
                        exception.message,
                        null
                    )
                }
            }
        }

        "refreshSleep" -> {
            lifecycleScope.launch {
                try {

                    val client = healthConnectClient

                        if (client == null) {
                            result.error(
                            "HEALTH_CONNECT_UNAVAILABLE",
                            "Health Connect is not available on this device.",
                                null
                            )
                        return@launch
                        }
                    val grantedPermissions =
                        client
                            .permissionController
                            .getGrantedPermissions()

                    val sleepPermission =
                        HealthPermission.getReadPermission(
                            SleepSessionRecord::class
                        )

                    if (
                        !grantedPermissions.contains(
                            sleepPermission
                        )
                    ) {
                        result.error(
                            "SLEEP_PERMISSION_MISSING",
                            "Health Connect sleep permission is not granted.",
                            null
                        )

                        return@launch
                    }

                    Log.d(
                        "AleraHealthConnect",
                        "Flutter requested sleep refresh"
                    )

                    readAndSendRecentSleep()

                    result.success(true)

                } catch (exception: Exception) {

                    Log.e(
                        "AleraHealthConnect",
                        "Sleep refresh failed",
                        exception
                    )

                    result.error(
                        "SLEEP_REFRESH_FAILED",
                        exception.message,
                        null
                    )
                }
            }
        }

        else -> {
            result.notImplemented()
        }
    }
}
    
MethodChannel(
    flutterEngine.dartExecutor.binaryMessenger,
    MONITORING_CHANNEL
).setMethodCallHandler { call, result ->

    when (call.method) {

        "setVitalSession" -> {
    val app = applicationContext
    val clear = call.arguments == null

    if (clear) {
        pendingMonitoringStart?.result?.success(false)
        pendingMonitoringStart = null
    }

    lifecycleScope.launch {
        try {
            if (clear) {
                MonitoringSessionStore.clear(app)
            } else {
                val session = MonitoringSession(
                    patientId = requireNotNull(
                        call.argument<String>("patientId")
                    ),
                    accessToken = requireNotNull(
                        call.argument<String>("accessToken")
                    ),
                    baseUrl = requireNotNull(
                        call.argument<String>("baseUrl")
                    )
                )

                MonitoringSessionStore.save(app, session)

                VitalUploadWorker.enqueue(app)
            }

            result.success(null)

        } catch (_: Exception) {
            result.error(
                "SESSION_FAILED",
                "Cannot update monitoring session",
                null
            )
        }
    }
}

        "startMonitoring" -> {

            val accessToken =
                call.argument<String>("accessToken")

            val patientId =
                call.argument<String>("patientId")

            val baseUrl =
                call.argument<String>("baseUrl")

            if (accessToken.isNullOrBlank() ||patientId.isNullOrBlank() ||baseUrl.isNullOrBlank()) {
                result.error(
                    "INVALID_MONITORING_SESSION",
                    "Patient monitoring requires authenticated session data.",
                    null
                )

                return@setMethodCallHandler
            }

            val bluetoothPermissionRequired =
                Build.VERSION.SDK_INT >=
                    Build.VERSION_CODES.S

            val bluetoothPermissionGranted =
                !bluetoothPermissionRequired ||
                    ContextCompat.checkSelfPermission(
                        this,
                        Manifest.permission.BLUETOOTH_CONNECT
                    ) == PackageManager.PERMISSION_GRANTED

            if (bluetoothPermissionGranted) {
                MonitoringServiceBridge.start(
                applicationContext,
                accessToken,
                patientId,
                baseUrl
                )

                result.success(true)

            } else {

                if (pendingMonitoringStart != null) {
                    result.error(
                        "MONITORING_PERMISSION_PENDING",
                        "Bluetooth permission request already in progress.",
                        null
                         )

                    return@setMethodCallHandler
                        }

                Log.d(
                    "AleraMonitoringBridge",
                    "Requesting Bluetooth connect permission"
                     )

                 pendingMonitoringStart =
                    PendingMonitoringStart(
                        accessToken = accessToken,
                        patientId = patientId,
                        baseUrl = baseUrl,
                        result = result
                    )

                bluetoothConnectPermissionLauncher.launch(
                    Manifest.permission.BLUETOOTH_CONNECT
                    )
         }
}

        "stopMonitoring" -> {
            MonitoringServiceBridge.stop(
                applicationContext
            )

            result.success(true)
        }

        else -> {
            result.notImplemented()
        }
    }
}

}
}