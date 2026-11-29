package dev.incident.android

import org.json.JSONObject

internal object XorCipher : PayloadCipher {
    override fun encrypt(plain: ByteArray) = ByteArray(plain.size) { (plain[it].toInt() xor 0x5a).toByte() }
    override fun decrypt(sealed: ByteArray) = encrypt(sealed)
}

internal fun incidentJson(id: String, ms: Long): JSONObject = JSONObject().put("id", id).put("captured_at", isoUtc(ms))
