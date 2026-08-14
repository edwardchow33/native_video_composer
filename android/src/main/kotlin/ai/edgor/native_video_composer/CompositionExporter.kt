package ai.edgor.native_video_composer

import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.EditedMediaItemSequence
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Exports the EDL to a single .mp4 via Media3 Transformer (no ffmpeg).
 * Concatenates the clipped [MediaItem]s into one [EditedMediaItemSequence].
 */
object CompositionExporter {

    fun export(
        context: Context,
        call: MethodCall,
        progress: EventSinkHolder,
        result: MethodChannel.Result,
    ) {
        val outputPath = call.argument<String>("outputPath")
        if (outputPath == null) {
            result.error("bad_args", "outputPath required", null)
            return
        }
        @Suppress("UNCHECKED_CAST")
        val clips = call.argument<List<Map<String, Any>>>("clips") ?: emptyList()

        val main = Handler(Looper.getMainLooper())
        main.post {
            try {
                File(outputPath).delete()

                val editedItems = clips.map { c ->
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
                    EditedMediaItem.Builder(item).build()
                }

                val sequence = EditedMediaItemSequence(editedItems)
                val composition = Composition.Builder(listOf(sequence)).build()

                val transformer = Transformer.Builder(context)
                    .addListener(object : Transformer.Listener {
                        override fun onCompleted(comp: Composition, exportResult: ExportResult) {
                            progress.send(1.0)
                            result.success(outputPath)
                        }

                        override fun onError(
                            comp: Composition,
                            exportResult: ExportResult,
                            exception: ExportException,
                        ) {
                            result.error("export_failed", exception.message, null)
                        }
                    })
                    .build()

                transformer.start(composition, outputPath)

                // Poll progress ~5/sec.
                val holder = ProgressHolder()
                val poller = object : Runnable {
                    override fun run() {
                        val state = transformer.getProgress(holder)
                        if (state != Transformer.PROGRESS_STATE_NOT_STARTED) {
                            progress.send(holder.progress / 100.0)
                            main.postDelayed(this, 200)
                        }
                    }
                }
                main.postDelayed(poller, 200)
            } catch (e: Exception) {
                result.error("export_failed", e.message, null)
            }
        }
    }
}
