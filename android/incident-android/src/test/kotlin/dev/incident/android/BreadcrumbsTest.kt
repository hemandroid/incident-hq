package dev.incident.android

import org.junit.Assert.assertEquals
import org.junit.Test

class BreadcrumbsTest {
    @Test fun keepsNewest50InOrder() {
        val b = Breadcrumbs()
        for (i in 0 until 60) b.add("m$i", now = 1764000000000 + i)
        val s = b.snapshot()
        assertEquals(50, s.size)
        assertEquals("m10", s.first()["m"])
        assertEquals("m59", s.last()["m"])
    }
}
