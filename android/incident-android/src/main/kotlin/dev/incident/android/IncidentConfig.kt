package dev.incident.android

data class IncidentConfig(
    val endpoint: String,
    val appToken: String,
    val appVersion: String,
    val commitSha: String,
    val captureAnr: Boolean = true,
    val anrThresholdMs: Long = 5_000,
) {
    init {
        require(endpoint.isNotBlank()) { "endpoint must not be blank" }
        require(appToken.isNotBlank()) { "appToken must not be blank" }
        require(anrThresholdMs > 0) { "anrThresholdMs must be positive" }
    }
}
