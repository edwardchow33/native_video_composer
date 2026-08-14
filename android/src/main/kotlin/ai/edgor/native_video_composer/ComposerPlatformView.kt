package ai.edgor.native_video_composer

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.view.View
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.ui.PlayerView
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory

/** Creates one [ComposerPlatformView] per mounted Flutter view. */
class ComposerViewFactory(private val messenger: BinaryMessenger) :
    PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
        return ComposerPlatformView(context, viewId, messenger)
    }
}

/**
 * ExoPlayer-backed preview surface.
 *
 * The timeline is a playlist of clipped [MediaItem]s (concat + trim, gapless).
 * ExoPlayer positions are per-window, so we keep cumulative offsets to expose a
 * single *global* timeline to Flutter (matching iOS's AVMutableComposition).
 */
class ComposerPlatformView(
    context: Context,
    viewId: Int,
    messenger: BinaryMessenger,
) : PlatformView, MethodChannel.MethodCallHandler {

    private val playerView = PlayerView(context)
    private val player = ExoPlayer.Builder(context).build()
    private val methodChannel =
        MethodChannel(messenger, "native_video_composer/player/$viewId")
    private val eventSink = EventSinkHolder()

    private val handler = Handler(Looper.getMainLooper())
    private var polling = false

    /** Start-of-clip offsets on the global timeline (ms), parallel to playlist. */
    private var offsetsMs: LongArray = LongArray(0)
    private var totalMs: Long = 0

    init {
        playerView.useController = false
        playerView.player = player
        playerView.setKeepContentOnPlayerReset(true)

        methodChannel.setMethodCallHandler(this)
        EventChannel(messenger, "native_video_composer/player/$viewId/events")
            .setStreamHandler(eventSink)

        player.addListener(object : Player.Listener {
            override fun onPlaybackStateChanged(state: Int) {
                val name = when (state) {
                    Player.STATE_BUFFERING -> "buffering"
                    Player.STATE_READY -> "ready"
                    Player.STATE_ENDED -> "completed"
                    else -> "idle"
                }
                emit(mapOf("type" to "state", "state" to name))
            }

            override fun onIsPlayingChanged(isPlaying: Boolean) {
                if (isPlaying) startPolling() else stopPolling()
            }

            override fun onPlayerError(error: PlaybackException) {
                emit(mapOf("type" to "state", "state" to "error"))
            }
        })
    }

    override fun getView(): View = playerView

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setTimeline" -> setTimeline(call, result)
            "play" -> {
                player.playWhenReady = true
                emit(mapOf("type" to "state", "state" to "playing"))
                result.success(null)
            }
            "pause" -> {
                player.playWhenReady = false
                emit(mapOf("type" to "state", "state" to "paused"))
                result.success(null)
            }
            "seek" -> seek(call, result)
            "setVolume" -> {
                player.volume = (call.argument<Number>("volume"))?.toFloat() ?: 1f
                result.success(null)
            }
            "dispose" -> {
                dispose()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun setTimeline(call: MethodCall, result: MethodChannel.Result) {
        @Suppress("UNCHECKED_CAST")
        val clips = call.argument<List<Map<String, Any>>>("clips") ?: emptyList()

        val previousGlobal = globalPositionMs()

        val items = ArrayList<MediaItem>(clips.size)
        val offsets = LongArray(clips.size)
        var cursor = 0L
        for ((i, c) in clips.withIndex()) {
            val start = (c["trimStartMs"] as Number).toLong()
            val end = (c["trimEndMs"] as Number).toLong()
            val item = MediaItem.Builder()
                .setUri(Uri.parse(c["sourcePath"] as String))
                .setClippingConfiguration(
                    MediaItem.ClippingConfiguration.Builder()
                        .setStartPositionMs(start)
                        .setEndPositionMs(end)
                        .build()
                )
                .build()
            items.add(item)
            offsets[i] = cursor
            cursor += (end - start)
        }
        offsetsMs = offsets
        totalMs = cursor

        player.setMediaItems(items)
        player.prepare()

        emit(mapOf("type" to "duration", "durationMs" to totalMs))

        // Restore playhead across the rebuild.
        if (previousGlobal > 0) {
            val clamped = previousGlobal.coerceAtMost(totalMs)
            val (index, local) = windowFor(clamped)
            player.seekTo(index, local)
        }
        result.success(totalMs.toInt())
    }

    private fun seek(call: MethodCall, result: MethodChannel.Result) {
        val ms = (call.argument<Number>("positionMs"))?.toLong() ?: 0L
        val precise = call.argument<Boolean>("precise") ?: true
        player.setSeekParameters(
            if (precise) SeekParameters.EXACT else SeekParameters.CLOSEST_SYNC
        )
        val (index, local) = windowFor(ms.coerceIn(0, totalMs))
        player.seekTo(index, local)
        emit(mapOf("type" to "position", "positionMs" to ms))
        result.success(null)
    }

    /** Map a global-timeline ms to (windowIndex, localMs). */
    private fun windowFor(globalMs: Long): Pair<Int, Long> {
        if (offsetsMs.isEmpty()) return 0 to 0L
        var index = 0
        for (i in offsetsMs.indices) {
            if (globalMs >= offsetsMs[i]) index = i else break
        }
        return index to (globalMs - offsetsMs[index])
    }

    private fun globalPositionMs(): Long {
        val index = player.currentMediaItemIndex
        if (index < 0 || index >= offsetsMs.size) return 0
        return offsetsMs[index] + player.currentPosition
    }

    private fun startPolling() {
        if (polling) return
        polling = true
        val tick = object : Runnable {
            override fun run() {
                if (!polling) return
                emit(mapOf("type" to "position", "positionMs" to globalPositionMs()))
                handler.postDelayed(this, 33)
            }
        }
        handler.post(tick)
    }

    private fun stopPolling() {
        polling = false
        handler.removeCallbacksAndMessages(null)
        emit(mapOf("type" to "position", "positionMs" to globalPositionMs()))
    }

    private fun emit(payload: Map<String, Any>) = eventSink.send(payload)

    override fun dispose() {
        stopPolling()
        methodChannel.setMethodCallHandler(null)
        player.release()
    }
}
