package com.fqapp.fqapp

import android.support.v4.media.session.PlaybackStateCompat
import kotlin.math.ceil
import kotlin.math.floor

/** A playback snapshot anchored to the same monotonic clock as PlaybackState. */
internal class ListenProgress @JvmOverloads constructor(
    positionMs: Long,
    durationMs: Long,
    speed: Float,
    val playing: Boolean,
    val updatedAtMs: Long,
    val playWhenReady: Boolean = playing
) {
    // A stalled decoder still offers Pause, but its position must not advance.
    val playbackState = when {
        !playWhenReady -> PlaybackStateCompat.STATE_PAUSED
        playing -> PlaybackStateCompat.STATE_PLAYING
        else -> PlaybackStateCompat.STATE_BUFFERING
    }
    val advancing = playbackState == PlaybackStateCompat.STATE_PLAYING
    val durationMs = durationMs.coerceAtLeast(0)
    val positionMs = positionMs.coerceIn(0, this.durationMs.takeIf { it > 0 } ?: Long.MAX_VALUE)
    val speed = speed.takeIf { it.isFinite() && it > 0 } ?: 1f

    fun positionAt(nowMs: Long): Long {
        if (!advancing || durationMs == 0L) return positionMs
        val elapsed = (nowMs - updatedAtMs).coerceAtLeast(0)
        val advance = (elapsed * speed.toDouble()).toLong()
        return positionMs + advance.coerceAtMost(durationMs - positionMs)
    }

    fun percentAt(nowMs: Long): Int? {
        if (durationMs == 0L) return null
        return (positionAt(nowMs) * 100.0 / durationMs).toInt()
    }

    // Wake for the next visible change. Short clips need a rate limit and
    // long chapters can cross a minute boundary before their next percent.
    fun nextUpdateDelayMs(nowMs: Long): Long? {
        val position = positionAt(nowMs)
        if (!advancing || position >= durationMs) return null
        // positionAt truncates fractional milliseconds. Target the first
        // integer position with a new label, anchored to the original clock.
        val nextPercent = ceil((percentAt(nowMs)!! + 1) * durationMs.toDouble() / 100)
        val nextMinute = durationMs - floor((remainingMinutesAt(nowMs) - 1) * 60_000.0 * speed)
        val due = ceil((minOf(nextPercent, nextMinute) - positionMs) / speed).toLong()
        val elapsed = (nowMs - updatedAtMs).coerceAtLeast(0)
        return (due - elapsed).coerceIn(1_000L, 60_000L)
    }

    fun remainingMinutesAt(nowMs: Long): Long =
        ceil((durationMs - positionAt(nowMs)) / (60_000.0 * speed)).toLong()
}
