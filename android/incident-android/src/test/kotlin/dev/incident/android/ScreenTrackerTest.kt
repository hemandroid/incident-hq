package dev.incident.android

import android.app.Activity
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Test

class ScreenTrackerTest {
    private class HomeActivity : Activity()
    private class CartActivity : Activity()
    private class PayActivity : Activity()

    @Test fun recordsSimpleClassNameOnResume() {
        val t = ScreenTracker()
        t.onActivityResumed(HomeActivity())
        val s = t.snapshot().single()
        assertEquals("HomeActivity", s["screen"])
        assertEquals(24, (s["t"] as String).length)
    }

    @Test fun keepsNewestOnly() {
        val t = ScreenTracker(capacity = 2)
        t.onActivityResumed(HomeActivity())
        t.onActivityResumed(CartActivity())
        t.onActivityResumed(PayActivity())
        assertEquals(listOf("CartActivity", "PayActivity"), t.snapshot().map { it["screen"] })
    }

    @Test fun defaultCapacityIs20() {
        val t = ScreenTracker()
        repeat(25) { t.onActivityResumed(HomeActivity()) }
        assertEquals(20, t.snapshot().size)
    }

    @Test fun currentIsTheResumedActivityUntilItPauses() {
        val t = ScreenTracker()
        val home = HomeActivity()
        t.onActivityResumed(home)
        assertSame(home, t.current())
        t.onActivityPaused(CartActivity())
        assertSame(home, t.current())
        t.onActivityPaused(home)
        assertNull(t.current())
    }
}
