package ai.edgor.native_video_composer

import android.content.Context
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.net.Uri
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import kotlin.concurrent.thread

/** Filmstrip thumbnails via MediaMetadataRetriever; also reads durations. */
object ThumbnailExtractor {

    fun extract(context: Context, call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("sourcePath")
        val stamps = call.argument<List<Number>>("timestampsMs")
        if (path == null || stamps == null) {
            result.error("bad_args", "sourcePath/timestampsMs required", null)
            return
        }
        val width = call.argument<Number>("width")?.toInt() ?: 160
        val height = call.argument<Number>("height")?.toInt() ?: 90
        val quality = call.argument<Number>("quality")?.toInt() ?: 70

        thread {
            val retriever = MediaMetadataRetriever()
            val out = ArrayList<Map<String, Any>>()
            try {
                retriever.setDataSource(context, Uri.parse(path))
                val dir = File(context.cacheDir, "nvc_thumbs").apply { mkdirs() }
                for (stamp in stamps) {
                    val ms = stamp.toLong()
                    val frame = retriever.getScaledFrameAtTime(
                        ms * 1000, // µs
                        MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                        width, height
                    ) ?: continue
                    val file = File(dir, "thumb_${path.hashCode()}_$ms.jpg")
                    FileOutputStream(file).use {
                        frame.compress(Bitmap.CompressFormat.JPEG, quality, it)
                    }
                    frame.recycle()
                    out.add(mapOf("timestampMs" to ms, "filePath" to file.absolutePath))
                }
            } catch (e: Exception) {
                android.os.Handler(android.os.Looper.getMainLooper()).post {
                    result.error("thumbnail_failed", e.message, null)
                }
                return@thread
            } finally {
                retriever.release()
            }
            android.os.Handler(android.os.Looper.getMainLooper()).post {
                result.success(out.sortedBy { it["timestampMs"] as Long })
            }
        }
    }

    fun readDuration(context: Context, call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("sourcePath")
        if (path == null) {
            result.error("bad_args", "sourcePath required", null)
            return
        }
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(context, Uri.parse(path))
            val ms = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toIntOrNull() ?: 0
            result.success(ms)
        } catch (e: Exception) {
            result.error("read_failed", e.message, null)
        } finally {
            retriever.release()
        }
    }
}
