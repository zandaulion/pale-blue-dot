package com.globe.app.earth

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.util.Log
import java.io.File
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

/**
 * Downloads near-real-time satellite imagery from NASA Worldview (VIIRS)
 * and extracts cloud coverage by brightness thresholding.
 *
 * The source image is a true-color equirectangular snapshot from the
 * NASA Worldview Snapshot API (VIIRS Corrected Reflectance).
 * Clouds appear as bright white pixels; land and ocean are darker.
 * We extract clouds by converting pixel brightness to a grayscale
 * cloud opacity value.
 */
class CloudMapProvider(private val context: Context) {

    data class Result(val bitmap: Bitmap, val timestamp: String, val stale: Boolean = false)

    companion object {
        private const val TAG = "CloudMapProvider"
        // Not "cloud_map.png": up to 3.13 that file could hold a blank picture.
        private const val CACHE_FILENAME = "satellite_clouds.png"
        private const val CACHE_MAX_AGE_MS = 6 * 60 * 60 * 1000L // 6 hours
        private const val META_FILENAME = "satellite_clouds_date.txt"

        // Brightness threshold: pixels above this are considered cloud.
        // Range 0.0-1.0. Lower = more clouds detected, higher = fewer.
        private const val CLOUD_THRESHOLD_LOW = 0.45f
        private const val CLOUD_THRESHOLD_HIGH = 0.75f

        /** The same camera flies on three satellites, and any of them can fail for weeks. Best first. */
        private val SATELLITES = listOf("NOAA20", "NOAA21", "SNPP")

        /** Yesterday in UTC; today's data may not be available yet. */
        private fun imageryDate(): String {
            val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC"))
            cal.add(Calendar.DAY_OF_YEAR, -1)
            val dateFormat = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            dateFormat.timeZone = TimeZone.getTimeZone("UTC")
            return dateFormat.format(cal.time)
        }

        private fun buildUrl(satellite: String, date: String): String =
            "https://wvs.earthdata.nasa.gov/api/v1/snapshot" +
                "?REQUEST=GetSnapshot" +
                "&LAYERS=VIIRS_${satellite}_CorrectedReflectance_TrueColor" +
                "&CRS=EPSG:4326" +
                "&BBOX=-90,-180,90,180" +
                "&WIDTH=2048&HEIGHT=1024" +
                "&FORMAT=image/jpeg" +
                "&TIME=$date"

        /**
         * A satellite without data still answers, with a black picture. The polar night is black
         * in every picture, but covers a fifth of it at most.
         */
        internal fun isBlank(pixels: IntArray): Boolean {
            val black = pixels.count { maxOf(it shr 16 and 0xFF, it shr 8 and 0xFF, it and 0xFF) < 8 }
            return black > pixels.size / 2
        }
    }

    /**
     * Fetches the cloud map, using the disk cache if fresh enough.
     * Returns null on failure. Call from a background thread.
     */
    fun fetch(): Result? {
        val cacheFile = File(context.cacheDir, CACHE_FILENAME)
        val metaFile = File(context.cacheDir, META_FILENAME)
        fun imageDate(): String = metaFile.takeIf { it.exists() }?.readText()?.trim()
            ?.takeIf { it.matches(Regex("\\d{4}-\\d{2}-\\d{2}")) } ?: "date unavailable"

        // Use cache if fresh
        if (cacheFile.exists() &&
            System.currentTimeMillis() - cacheFile.lastModified() < CACHE_MAX_AGE_MS
        ) {
            val bmp = BitmapFactory.decodeFile(cacheFile.absolutePath)
            if (bmp != null) {
                Log.d(TAG, "Loaded cloud map from cache")
                return Result(bmp, imageDate())
            }
        }

        // Download
        return try {
            val requestedDate = imageryDate()
            val cloudBmp = downloadClouds(requestedDate)

            // Cache the processed cloud map
            val temporary = File(context.cacheDir, "$CACHE_FILENAME.tmp")
            temporary.outputStream().use { out ->
                cloudBmp.compress(Bitmap.CompressFormat.PNG, 90, out)
            }
            if (!temporary.renameTo(cacheFile)) {
                temporary.copyTo(cacheFile, overwrite = true)
                temporary.delete()
            }
            metaFile.writeText(requestedDate)

            Log.d(TAG, "Cloud map ready: ${cloudBmp.width}x${cloudBmp.height}")
            Result(cloudBmp, requestedDate)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to download cloud map, using procedural fallback", e)
            // Try stale cache as last resort
            if (cacheFile.exists()) {
                val bmp = BitmapFactory.decodeFile(cacheFile.absolutePath)
                if (bmp != null) Result(bmp, imageDate(), stale = true) else null
            } else {
                null
            }
        }
    }

    /** Clouds from the first satellite that has a picture of the day. */
    private fun downloadClouds(date: String): Bitmap {
        var failure: Exception? = null
        for (satellite in SATELLITES) {
            try {
                return extractClouds(download(buildUrl(satellite, date)))
            } catch (e: Exception) {
                Log.w(TAG, "No usable picture from $satellite", e)
                failure = e
            }
        }
        throw failure ?: IllegalStateException("No satellites")
    }

    private fun download(url: String): Bitmap {
        Log.d(TAG, "Downloading satellite imagery: $url")
        val connection = URL(url).openConnection().apply {
            connectTimeout = 15_000
            readTimeout = 30_000
        }
        val bytes = connection.getInputStream().use { input ->
            val output = java.io.ByteArrayOutputStream()
            val chunk = ByteArray(8192)
            while (true) {
                val count = input.read(chunk)
                if (count < 0) break
                if (output.size() + count > 12 * 1024 * 1024) error("Cloud response too large")
                output.write(chunk, 0, count)
            }
            output.toByteArray()
        }
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: error("Not a picture")
    }

    /**
     * Extracts clouds from a true-color satellite image by brightness thresholding.
     * Returns a grayscale bitmap where white = cloud, black = clear sky. Recycles the source.
     */
    private fun extractClouds(source: Bitmap): Bitmap {
        val w = source.width
        val h = source.height
        val pixels = IntArray(w * h)
        source.getPixels(pixels, 0, w, 0, 0, w, h)
        source.recycle()
        if (isBlank(pixels)) error("Blank picture")

        for (i in pixels.indices) {
            val pixel = pixels[i]
            val r = Color.red(pixel)
            val g = Color.green(pixel)
            val b = Color.blue(pixel)

            // Perceived brightness (luminance)
            val brightness = (0.299f * r + 0.587f * g + 0.114f * b) / 255f

            // Smooth threshold: ramp from 0 at CLOUD_THRESHOLD_LOW to 1 at CLOUD_THRESHOLD_HIGH
            val cloud = ((brightness - CLOUD_THRESHOLD_LOW) /
                (CLOUD_THRESHOLD_HIGH - CLOUD_THRESHOLD_LOW)).coerceIn(0f, 1f)

            // Also check saturation — clouds are whitish (low saturation).
            // Land can be bright but colorful.
            val maxC = maxOf(r, g, b)
            val minC = minOf(r, g, b)
            val saturation = if (maxC > 0) (maxC - minC).toFloat() / maxC else 0f
            val satFactor = (1f - saturation * 2f).coerceIn(0f, 1f)

            val value = (cloud * satFactor * 255f).toInt().coerceIn(0, 255)
            pixels[i] = Color.rgb(value, value, value)
        }

        val result = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        result.setPixels(pixels, 0, w, 0, 0, w, h)
        return result
    }

}
