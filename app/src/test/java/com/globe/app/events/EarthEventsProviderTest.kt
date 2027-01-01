package com.globe.app.events

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class EarthEventsProviderTest {
    @Test
    fun takesTheFirstSourcePeopleCanRead() {
        assertEquals(
            "https://volcano.si.edu/volcano.cfm?vn=211060",
            EarthEventsProvider.readablePage(
                listOf("https://irwin.doi.gov/observer/incidents/1", "http://volcano.si.edu/volcano.cfm?vn=211060")
            )
        )
        assertNull(EarthEventsProvider.readablePage(listOf("ftp://example.org/", "")))
        assertNull(EarthEventsProvider.readablePage(emptyList()))
    }
}
