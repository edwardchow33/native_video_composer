package ai.edgor.native_video_composer

import android.content.Context
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/**
 * Plugin entry point.
 *
 * Registers:
 *  - the platform-view factory `native_video_composer/preview`
 *  - the global method channel `native_video_composer/global`
 *  - the export progress event channel
 */
class NativeVideoComposerPlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var globalChannel: MethodChannel
    private lateinit var context: Context
    private val exportProgress = EventSinkHolder()

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext

        binding.platformViewRegistry.registerViewFactory(
            "native_video_composer/preview",
            ComposerViewFactory(binding.binaryMessenger)
        )

        globalChannel = MethodChannel(binding.binaryMessenger, "native_video_composer/global")
        globalChannel.setMethodCallHandler(this)

        EventChannel(binding.binaryMessenger, "native_video_composer/export/progress")
            .setStreamHandler(exportProgress)
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "generateThumbnails" -> ThumbnailExtractor.extract(context, call, result)
            "export" -> CompositionExporter.export(context, call, exportProgress, result)
            "readDuration" -> ThumbnailExtractor.readDuration(context, call, result)
            else -> result.notImplemented()
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        globalChannel.setMethodCallHandler(null)
    }
}

/** Lets a method call push events onto an [EventChannel] stream. */
class EventSinkHolder : EventChannel.StreamHandler {
    @Volatile private var sink: EventChannel.EventSink? = null
    private val mainHandler = android.os.Handler(android.os.Looper.getMainLooper())

    fun send(value: Any) {
        mainHandler.post { sink?.success(value) }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }
}
