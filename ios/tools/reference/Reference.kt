// Writes reference values from the Android app's own code, which the Swift tests compare against.
// Run ios/tools/reference/generate.sh after changing the Kotlin astronomy.
package com.globe.app.places

import com.globe.app.astro.Ephemeris
import com.globe.app.eclipse.EclipseCatalog
import com.globe.app.eclipse.EclipseDetector
import com.globe.app.eclipse.EclipseGeometry
import com.globe.app.eclipse.EclipseShading
import com.globe.app.stars.StarsModel
import java.io.File
import java.util.TimeZone

/** Stand-ins for the Android classes that Daylight.kt needs. */
data class SavedPlace(val id: String, val name: String, val lat: Double, val lon: Double, val zoneId: String?)
object PlaceStore { fun validZone(id: String) = TimeZone.getAvailableIDs().contains(id) }

private val places = listOf(
    SavedPlace("", "", 44.43, 26.10, "Europe/Bucharest"),
    SavedPlace("", "", 69.65, 18.96, "Europe/Oslo"),
    SavedPlace("", "", -36.85, 174.76, "Pacific/Auckland"),
    SavedPlace("", "", 21.31, -157.86, "Pacific/Honolulu"),
    SavedPlace("", "", -77.85, 166.67, "Antarctica/McMurdo"),
    SavedPlace("", "", 27.72, 85.32, "Asia/Kathmandu"),
    SavedPlace("", "", 0.0, 0.0, null)
)

fun main(args: Array<String>) {
    val out = File(args[1])
    val hour = 3_600_000L
    out.resolve("ephemeris.tsv").printWriter().use { w ->
        var t = -2_208_988_800_000L // 1900-01-01
        while (t < 4_133_980_800_000L) { // 2101-01-01
            val b = Ephemeris.at(t)
            w.println((listOf(t) + b.sun.toList() + b.moon.toList()).joinToString("\t"))
            t += 97 * 24 * hour + 12_345_678L
        }
    }
    val eclipses = EclipseCatalog.parse(File(args[0]).readText())
    out.resolve("local.tsv").printWriter().use { w ->
        eclipses.filter { it.kind == EclipseCatalog.Kind.SOLAR }.filterIndexed { i, _ -> i % 9 == 0 }.forEach { e ->
            for ((dLat, dLon) in listOf(0.0 to 0.0, 12.0 to -25.0)) {
                val lat = (e.lat - dLat).coerceIn(-90.0, 90.0)
                val lon = (e.lon + dLon + 540.0) % 360.0 - 180.0
                val l = EclipseGeometry.localSolar(e.greatestMs - 3 * hour, e.greatestMs + 3 * hour, lat, lon)
                val v = EclipseGeometry.solarView(Ephemeris.at(e.greatestMs), lat, lon)
                w.println(listOf(e.greatestMs, lat, lon, l.partialBegin, l.centralBegin, l.maximum, l.centralEnd,
                    l.partialEnd, l.maxObscuration, l.sunAltitudeAtMaxDeg, l.total, v.moonX, v.moonY).joinToString("\t"))
            }
        }
    }
    out.resolve("states.tsv").printWriter().use { w ->
        for (e in eclipses.filterIndexed { i, _ -> i % 5 == 0 }) for (h in listOf(-9L, -5L, -3L, -1L, 0L, 2L, 4L, 7L)) {
            val t = e.greatestMs + h * hour
            val s = EclipseShading.at(t)
            w.println(listOf(t, EclipseDetector.detect(t), s.solar, s.lunar).joinToString("\t"))
        }
    }
    out.resolve("daylight.tsv").printWriter().use { w ->
        for (p in places) for (day in 0 until 731 step 17) {
            val t = 1_767_225_600_000L + day * 24 * hour + (day % 24) * hour // from 2026-01-01
            val d = Daylight.at(p, t)
            w.println(listOf(p.lat, p.lon, p.zoneId, t, d.state, d.sunriseMs, d.sunsetMs, d.daylightMinutes, d.isDay).joinToString("\t"))
        }
    }
    out.resolve("stars.tsv").printWriter().use { w ->
        val stars = StarsModel.generateVertexData()
        for (i in 0 until StarsModel.starCount step 799) {
            w.println((listOf<Any>(i) + (0 until 8).map { stars.get(i * 8 + it) }).joinToString("\t"))
        }
    }
}
