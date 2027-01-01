package com.globe.app.earth

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CloudMapProviderTest {
    @Test
    fun aMostlyBlackPictureIsBlank() {
        val black = 0xFF000000.toInt()
        val sea = 0xFF102040.toInt()
        assertTrue(CloudMapProvider.isBlank(IntArray(100) { black }))
        // JPEG noise in the black
        assertTrue(CloudMapProvider.isBlank(IntArray(100) { 0xFF030201.toInt() }))
        // A polar night
        assertFalse(CloudMapProvider.isBlank(IntArray(100) { if (it < 20) black else sea }))
    }
}
