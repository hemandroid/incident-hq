package dev.incident.android

import java.text.SimpleDateFormat
import java.util.ArrayDeque
import java.util.Date
import java.util.Locale
import java.util.TimeZone

// SimpleDateFormat, not java.time: minSdk 23 and java.time needs API 26.
private fun isoUtcFormat() =
    SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US)
        .apply { timeZone = TimeZone.getTimeZone("UTC") }

internal fun isoUtc(millis: Long): String = isoUtcFormat().format(Date(millis))

internal fun parseIsoUtc(iso: String): Long = isoUtcFormat().parse(iso)!!.time

// Bounded FIFO shared by breadcrumbs and screens: oldest entry drops once capacity is reached.
internal class BoundedLog<T>(private val capacity: Int) {
    private val items = ArrayDeque<T>()

    @Synchronized
    fun add(item: T) {
        if (items.size >= capacity) items.removeFirst()
        items.addLast(item)
    }

    @Synchronized
    fun snapshot(): List<T> = items.toList()
}

class Breadcrumbs(capacity: Int = 50) {
    private val log = BoundedLog<Map<String, Any>>(capacity)

    fun add(message: String, now: Long = System.currentTimeMillis()) =
        log.add(mapOf("t" to isoUtc(now), "m" to message))

    fun snapshot(): List<Map<String, Any>> = log.snapshot()
}
