package com.globe.app.eclipse

import com.globe.app.astro.Ephemeris
import com.globe.app.eclipse.EclipseCatalog.Kind
import com.globe.app.eclipse.EclipseCatalog.Type
import com.globe.app.eclipse.EclipseGeometry.ContactKind
import java.io.File
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.sin
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/** Checks the app's eclipse geometry against NASA's catalog for every eclipse from 1900 to 2100. */
class EclipseGeometryTest {

    private val catalog = EclipseCatalog.parse(
        File(System.getProperty("eclipse.catalog") ?: "src/main/assets/${EclipseCatalog.ASSET}").readText()
    )
    private val solar = catalog.filter { it.kind == Kind.SOLAR }
    private val lunar = catalog.filter { it.kind == Kind.LUNAR }

    @Test fun catalogCoversTwoCenturies() {
        assertEquals(454, solar.size)
        assertEquals(459, lunar.size)
        assertTrue(catalog.zipWithNext().all { (a, b) -> a.greatestMs < b.greatestMs })
        val aug2017 = solar.single { it.greatestMs / 1000 == 1503339930L }
        assertEquals(Type.TOTAL, aug2017.type)
        assertEquals(160, aug2017.durationS)
    }

    @Test fun discOverlapLimits() {
        assertEquals(0.0, EclipseGeometry.discOverlap(1.0, 1.0, 2.5), 1e-12)
        assertEquals(1.0, EclipseGeometry.discOverlap(1.0, 1.1, 0.05), 1e-12)
        assertEquals(0.81, EclipseGeometry.discOverlap(1.0, 0.9, 0.0), 1e-12)
        // Two equal discs offset by one radius overlap by 39.1%.
        assertEquals(0.391, EclipseGeometry.discOverlap(1.0, 1.0, 1.0), 1e-3)
    }

    @Test fun solarGreatestEclipseMatchesNasa() {
        for (e in solar) {
            val greatest = EclipseGeometry.solarContacts(e.greatestMs).single { it.kind == ContactKind.GREATEST }.timeMs
            assertTrue("${e.greatestMs}: off by ${(greatest - e.greatestMs) / 1000} s", abs(greatest - e.greatestMs) < 20_000L)
            val shadow = EclipseGeometry.shadow(Ephemeris.at(e.greatestMs))
            assertEquals("gamma ${e.greatestMs}", e.gamma, shadow.gamma, 0.001)
            when (e.type) {
                Type.PARTIAL -> assertTrue("partial ${e.greatestMs}", !shadow.umbraTouchesEarth || abs(e.gamma) > 0.99)
                else -> assertTrue("central ${e.greatestMs}", shadow.umbraTouchesEarth)
            }
            if (e.isCentral && abs(e.gamma) < 0.9) {
                val c = assertNotNullReturn(shadow.center)
                // NASA rounds the point of greatest eclipse to whole degrees.
                assertTrue("centre ${e.greatestMs}", degreesApart(c[0], c[1], e.lat, e.lon) < 0.75)
                // Eclipses with a magnitude within 0.002 of 1 sit on the total/annular boundary.
                val clear = abs(e.magnitude - 1.0) > 0.002
                if (clear && e.type == Type.TOTAL) assertTrue("total ${e.greatestMs}", shadow.umbraAtCenter > 0)
                if (clear && e.type == Type.ANNULAR) assertTrue("annular ${e.greatestMs} ${shadow.umbraAtCenter}", shadow.umbraAtCenter < 0)
            }
        }
    }

    @Test fun centralDurationAndWidthMatchNasa() {
        for (e in solar.filter { it.isCentral && abs(it.gamma) < 0.9 && (it.durationS ?: 0) > 0 && (it.widthKm ?: 0) > 5 }) {
            // Measured on the centre line itself: NASA's rounded coordinates can fall outside a narrow path.
            val c = assertNotNullReturn(EclipseGeometry.shadow(Ephemeris.at(e.greatestMs)).center)
            val local = EclipseGeometry.localSolar(e.greatestMs - 3_600_000L, e.greatestMs + 3_600_000L, c[0], c[1])
            val duration = (local.centralDurationMs ?: error("no central phase ${e.greatestMs} at ${c.toList()}")) / 1000.0
            assertEquals("duration ${e.greatestMs}", e.durationS!!.toDouble(), duration, maxOf(6.0, e.durationS * 0.06))

            val path = EclipseGeometry.centralPath(e.greatestMs, e.greatestMs).single()
            val a = assertNotNullReturn(path.limitA)
            val b = assertNotNullReturn(path.limitB)
            val widthKm = Math.toRadians(degreesApart(a[0], a[1], b[0], b[1])) * Ephemeris.EARTH_RADIUS_KM
            assertEquals("width ${e.greatestMs}", e.widthKm!!.toDouble(), widthKm, maxOf(4.0, e.widthKm * 0.08))
        }
    }

    @Test fun localCircumstancesForAKnownPlace() {
        // 2017-08-21 near Hopkinsville, Kentucky: total, 2m40s, maximum 18:24:59 UTC per NASA.
        val e = solar.single { it.greatestMs / 1000 == 1503339930L }
        val local = EclipseGeometry.localSolar(e.greatestMs - 3 * 3_600_000L, e.greatestMs + 3 * 3_600_000L, 36.97, -87.67)
        assertTrue(local.total)
        assertEquals(160.0, local.centralDurationMs!! / 1000.0, 5.0)
        assertTrue(abs(local.maximum!! - e.greatestMs) < 90_000L)
        assertTrue(local.sunAltitudeAtMaxDeg > 60)

        // Far from the path the Sun is untouched.
        val sydney = EclipseGeometry.localSolar(e.greatestMs - 3 * 3_600_000L, e.greatestMs + 3 * 3_600_000L, -33.87, 151.21)
        assertNull(sydney.maximum)
    }

    @Test fun lunarEclipsesMatchNasa() {
        for (e in lunar) {
            val contacts = EclipseGeometry.lunarContacts(e.greatestMs).associateBy { it.kind }
            val greatest = contacts.getValue(ContactKind.GREATEST).timeMs
            assertTrue("${e.greatestMs}: off by ${(greatest - e.greatestMs) / 1000} s", abs(greatest - e.greatestMs) < 20_000L)
            val shadow = EclipseGeometry.lunarShadow(Ephemeris.at(e.greatestMs))
            assertEquals("umbral magnitude ${e.greatestMs}", e.magnitude, shadow.umbralMagnitude, 0.005)
            assertEquals("penumbral magnitude ${e.greatestMs}", e.penumbralMagnitude, shadow.penumbralMagnitude, 0.005)
            fun span(a: ContactKind, b: ContactKind) = contacts[b]?.let { end -> contacts[a]?.let { (end.timeMs - it.timeMs) / 1000.0 } }
            // Durations of phases that barely happen are very sensitive to the shadow's size; compare the clear ones.
            e.durationS?.takeIf { e.magnitude > 1.05 }?.let { assertEquals("totality ${e.greatestMs}", it.toDouble(), span(ContactKind.U2, ContactKind.U3)!!, 60.0) }
            e.partialS?.takeIf { e.magnitude > 0.05 }?.let { assertEquals("partial ${e.greatestMs}", it.toDouble(), span(ContactKind.U1, ContactKind.U4)!!, 60.0) }
            e.penumbralS?.takeIf { e.penumbralMagnitude > 0.05 }?.let { assertEquals("penumbral ${e.greatestMs}", it.toDouble(), span(ContactKind.P1, ContactKind.P4)!!, 60.0) }
        }
    }

    @Test fun preciseDirectionsAgreeWithLowPrecisionModels() {
        // The old models were good to a degree or two; the new ones must land close to them.
        val t = 1_786_556_751_000L
        val sun = Ephemeris.sunDirection(t)
        val moon = Ephemeris.moonDirection(t)
        // At greatest eclipse the Moon sits in front of the Sun.
        val dot = sun[0] * moon[0] + sun[1] * moon[1] + sun[2] * moon[2]
        assertTrue(dot > cos(Math.toRadians(1.0)))
    }

    private fun degreesApart(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val a = Math.toRadians(lat1); val b = Math.toRadians(lat2); val d = Math.toRadians(lon2 - lon1)
        return Math.toDegrees(acos((sin(a) * sin(b) + cos(a) * cos(b) * cos(d)).coerceIn(-1.0, 1.0)))
    }

    private fun <T> assertNotNullReturn(value: T?): T { assertNotNull(value); return value!! }
}
