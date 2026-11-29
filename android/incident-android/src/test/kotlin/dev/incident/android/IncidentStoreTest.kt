package dev.incident.android

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class IncidentStoreTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun readsOldestFirst() {
        val s = IncidentStore(tmp.newFolder(), XorCipher)
        s.write(incidentJson("id-2", 1764000000002L)); s.write(incidentJson("id-0", 1764000000000L)); s.write(incidentJson("id-1", 1764000000001L))
        assertEquals(listOf("id-0", "id-1", "id-2"), s.readAll().map { it.second.getString("id") })
    }

    @Test fun namesFileFromParsedCapturedAt() {
        val dir = tmp.newFolder()
        IncidentStore(dir, XorCipher).write(incidentJson("id-2", 1764000000002L))
        assertEquals(listOf("1764000000002-id-2.inc"), dir.list()!!.toList())
    }

    @Test fun garbageCapturedAtStillWrites() {
        val s = IncidentStore(tmp.newFolder(), XorCipher)
        s.write(JSONObject().put("id", "x").put("captured_at", "not-a-date"))
        assertEquals(listOf("x"), s.readAll().map { it.second.getString("id") })
    }

    @Test fun unsafeIdNeverEscapesDir() {
        val root = tmp.newFolder()
        val dir = File(root, "q")
        val s = IncidentStore(dir, XorCipher)
        for (bad in listOf("../evil", "/abs", "", "a/b", "x".repeat(65))) {
            s.write(JSONObject().put("id", bad).put("captured_at", isoUtc(1764000000000)))
        }
        assertEquals(listOf("q"), root.list()!!.toList())
        val names = dir.list()!!.toList()
        assertEquals(5, names.size)
        assertTrue(names.all { Regex("1764000000000-[0-9a-f-]{36}\\.inc").matches(it) })
        assertEquals(5, s.readAll().size)
    }

    @Test fun failedWriteLeavesNoTmp() {
        val dir = tmp.newFolder()
        val s = IncidentStore(dir, XorCipher)
        // A directory squatting on the target name makes renameTo fail.
        File(dir, "1764000000000-id-0.inc").mkdir()
        try {
            s.write(incidentJson("id-0", 1764000000000L))
            fail("expected IOException")
        } catch (e: java.io.IOException) {
            assertTrue(e.message!!.contains("rename failed"))
        }
        assertEquals(listOf("1764000000000-id-0.inc"), dir.list()!!.toList())
    }

    @Test fun capsAtMaxFilesDroppingOldest() {
        val dir = tmp.newFolder()
        val s = IncidentStore(dir, XorCipher)
        for (i in 0 until 55) s.write(incidentJson("id-$i", 1764000000000L + i))
        val ids = s.readAll().map { it.second.getString("id") }
        assertEquals(50, ids.size)
        assertEquals("id-5", ids.first())
        assertEquals("id-54", ids.last())
    }

    @Test fun deletesCorruptFilesAndIgnoresTmp() {
        val dir = tmp.newFolder()
        val s = IncidentStore(dir, XorCipher)
        s.write(incidentJson("id-0", 1764000000000L))
        val bad = File(dir, "1-bad.inc").apply { writeBytes(byteArrayOf(1, 2, 3)) }
        val partial = File(dir, "2-x.inc.tmp").apply { writeText("partial") }
        assertEquals(1, s.readAll().size)
        assertFalse(bad.exists())
        assertEquals(true, partial.exists())
    }

    @Test fun deleteRemovesFiles() {
        val s = IncidentStore(tmp.newFolder(), XorCipher)
        s.write(incidentJson("id-0", 1764000000000L))
        s.delete(s.readAll().map { it.first })
        assertEquals(0, s.readAll().size)
    }
}
