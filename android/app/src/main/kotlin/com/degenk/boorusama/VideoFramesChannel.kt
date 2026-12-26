package com.degenk.boorusama

import android.graphics.Bitmap
import android.graphics.Color
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread
import kotlin.math.max
import kotlin.math.roundToInt

/** Reads still frames from video files. */
class VideoFramesChannel(private val messenger: BinaryMessenger) {
    private val mainHandler = Handler(Looper.getMainLooper())

    fun register() {
        MethodChannel(messenger, "video_frames").setMethodCallHandler { call, result ->
            val path = call.argument<String>("path")
            val count = call.argument<Int>("count")
            val maxSize = call.argument<Int>("maxSize")
            if (call.method != "read" || path == null || count == null || maxSize == null) {
                result.notImplemented()
                return@setMethodCallHandler
            }

            // Decoding can take seconds.
            thread(name = "video-frames") {
                val frames = try {
                    read(path, count, maxSize)
                } catch (_: Throwable) {
                    // Files the system can't decode, or that need too much memory.
                    emptyList()
                }
                mainHandler.post { result.success(frames) }
            }
        }
    }

    private fun read(path: String, count: Int, maxSize: Int): List<ByteArray> {
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(path)
            val duration = retriever
                .extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0

            // The first frame comes first, as most sites use it as thumbnail.
            val times = (0 until count).map { duration * 1000 * it / count }.distinct()
            var blank: ByteArray? = null
            val frames = mutableListOf<ByteArray>()

            for (time in times) {
                val frame = retriever.getFrameAtTime(
                    time,
                    MediaMetadataRetriever.OPTION_CLOSEST_SYNC,
                ) ?: continue
                val small = shrink(frame, maxSize)
                val bytes = encode(small)
                val isBlank = isBlank(small)
                if (small !== frame) frame.recycle()
                small.recycle()

                when {
                    // Black intros look like every other dark picture.
                    isBlank -> blank = blank ?: bytes
                    // Short videos can have a single key frame.
                    frames.none { it.contentEquals(bytes) } -> frames.add(bytes)
                }
            }

            return frames.ifEmpty { listOfNotNull(blank) }
        } finally {
            retriever.release()
        }
    }

    private fun shrink(frame: Bitmap, maxSize: Int): Bitmap {
        val scale = maxSize.toDouble() / max(frame.width, frame.height)
        if (scale >= 1) return frame

        return Bitmap.createScaledBitmap(
            frame,
            max(1, (frame.width * scale).roundToInt()),
            max(1, (frame.height * scale).roundToInt()),
            true,
        )
    }

    private fun encode(frame: Bitmap): ByteArray {
        val output = ByteArrayOutputStream()
        frame.compress(Bitmap.CompressFormat.JPEG, 92, output)

        return output.toByteArray()
    }

    /** Whether the frame is almost a single brightness. */
    private fun isBlank(frame: Bitmap): Boolean {
        val tiny = Bitmap.createScaledBitmap(frame, 16, 16, true)
        val pixels = IntArray(16 * 16)
        tiny.getPixels(pixels, 0, 16, 0, 0, 16, 16)
        if (tiny !== frame) tiny.recycle()

        val brightness = pixels.map {
            (Color.red(it) * 299 + Color.green(it) * 587 + Color.blue(it) * 114) / 1000
        }

        return brightness.max() - brightness.min() < 12
    }
}
