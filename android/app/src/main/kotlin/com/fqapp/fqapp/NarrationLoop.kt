package com.fqapp.fqapp

import android.content.Context
import android.media.AudioAttributes
import android.media.MediaPlayer

/** Auxiliary output only. Never request audio focus or publish a media session. */
internal class NarrationLoop(private val allowed: Set<String>) {
    private var player: MediaPlayer? = null
    private var track: String? = null
    private var gain = 0f
    private var prepared = false

    fun update(context: Context, key: String?, level: Float, resolve: (String) -> String) {
        gain = level.coerceIn(0f, .6f)
        if (key == null || key !in allowed || gain == 0f) {
            release()
            return
        }
        if (track == key && player != null) {
            if (prepared) player?.setVolume(gain, gain)
            return
        }
        release()
        val next = MediaPlayer()
        player = next
        track = key
        try {
            next.setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC).build())
            context.assets.openFd(resolve("assets/narration/$key.m4a")).use {
                next.setDataSource(it.fileDescriptor, it.startOffset, it.length)
            }
            next.isLooping = true
            next.setOnErrorListener { failed, _, _ ->
                if (player === failed) release()
                true
            }
            next.setOnPreparedListener {
                if (player === it) {
                    prepared = true
                    it.setVolume(gain, gain)
                    it.start()
                }
            }
            next.prepareAsync()
        } catch (error: Exception) {
            release()
            throw error
        }
    }

    fun release() {
        val previous = player
        player = null
        track = null
        prepared = false
        previous?.release()
    }
}
