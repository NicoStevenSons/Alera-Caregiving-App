package com.alera.payloadextraction.session

import java.net.URI
import java.util.UUID

class MonitoringSession(
    patientId: String,
    val accessToken: String,
    baseUrl: String
) {

    val patientId = UUID.fromString(patientId).toString()

    val baseUrl = baseUrl.trimEnd('/')

    init {

    
        require(
            this.patientId.equals(
                patientId,
                ignoreCase = true
            )
        )

       
        require(
            accessToken.isNotBlank() &&
            accessToken.none { it.isWhitespace() }
        )

       
        val uri = URI(this.baseUrl)

        require(
            uri.scheme.equals(
                "https",
                ignoreCase = true
            ) && uri.host != null
        )

        require(
            uri.userInfo == null &&
            uri.query == null &&
            uri.fragment == null
        )
    }
}