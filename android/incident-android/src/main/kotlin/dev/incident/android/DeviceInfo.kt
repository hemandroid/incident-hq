package dev.incident.android

import android.os.Build

object DeviceInfo {
    fun snapshot(): Map<String, Any?> = mapOf(
        "manufacturer" to Build.MANUFACTURER,
        "model" to Build.MODEL,
        "sdk_int" to Build.VERSION.SDK_INT,
        "abi" to Build.SUPPORTED_ABIS?.firstOrNull(),
    )
}
