package com.fqapp.fqapp

import kotlin.math.ceil

/** A playback snapshot anchored to the same monotonic clock as PlaybackState. */
internal class ListenProgress(
    positionMs: Long,
    durationMs: Long,
    speed: Float,
    val playing: Boolean,
    val updatedAtMs: Long
) {
    val durationMs = durationMs.coerceAtLeast(0)
    val positionMs = positionMs.coerceIn(0, this.durationMs.takeIf { it > 0 } ?: Long.MAX_VALUE)
    val speed = speed.takeIf { it.isFinite() && it > 0 } ?: 1f

    fun positionAt(nowMs: Long): Long {
        if (!playing || durationMs == 0L) return positionMs
        val elapsed = (nowMs - updatedAtMs).coerceAtLeast(0)
        val advance = (elapsed * speed.toDouble()).toLong()
        return positionMs + advance.coerceAtMost(durationMs - positionMs)
    }

    fun percentAt(nowMs: Long): Int? {
        if (durationMs == 0L) return null
        return (positionAt(nowMs) * 100.0 / durationMs).toInt()
    }

    fun remainingMinutesAt(nowMs: Long): Long =
        ceil((durationMs - positionAt(nowMs)) / (60_000.0 * speed)).toLong()
}
