package dev.incident.android

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File

class LastFrameStoreTest {
    @get:Rule val tmp = TemporaryFolder()

    @Test fun writeThenReadReturnsPngAndTime() {
        val dir = tmp.newFolder()
        val store = LastFrameStore(dir, XorCipher)
        store.write(byteArrayOf(1, 2, 3), nowMs = 1_764_000_000_000)
        val frame = store.read()!!
        assertArrayEquals(byteArrayOf(1, 2, 3), frame.png)
        assertEquals(1_764_000_000_000, frame.capturedAtMs)
        assertFalse(File(dir, "last-frame.bin").readBytes().contentEquals(byteArrayOf(1, 2, 3)))
    }

    @Test fun touchMovesTheTimeWithoutRewriting() {
        val dir = tmp.newFolder()
        val store = LastFrameStore(dir, XorCipher)
        store.write(byteArrayOf(1), nowMs = 1_764_000_000_000)
        val sealed = File(dir, "last-frame.bin").readBytes()
        store.touch(nowMs = 1_764_000_004_000)
        assertArrayEquals(sealed, File(dir, "last-frame.bin").readBytes())
        assertEquals(1_764_000_004_000, store.read()!!.capturedAtMs)
    }

    @Test fun rotateKeepsLastLaunchFrameForOneTake() {
        val store = LastFrameStore(tmp.newFolder(), XorCipher)
        store.write(byteArrayOf(5), nowMs = 1_764_000_000_000)
        store.rotate()
        assertNull(store.read())
        assertArrayEquals(byteArrayOf(5), store.takePrevious()!!.png)
        assertNull(store.takePrevious())
    }

    @Test fun unreadableFrameIsDeleted() {
        val dir = tmp.newFolder()
        File(dir, "last-frame.bin").writeBytes(byteArrayOf(1))
        val store = LastFrameStore(dir, object : PayloadCipher {
            override fun encrypt(plain: ByteArray) = plain
            override fun decrypt(sealed: ByteArray): ByteArray = throw IllegalStateException("bad tag")
        })
        assertNull(store.read())
        assertFalse(File(dir, "last-frame.bin").exists())
    }

    @Test fun clearAllRemovesBothFiles() {
        val dir = tmp.newFolder()
        val store = LastFrameStore(dir, XorCipher)
        store.write(byteArrayOf(1), 1_764_000_000_000); store.rotate(); store.write(byteArrayOf(2), 1_764_000_001_000)
        store.clearAll()
        assertEquals(0, dir.listFiles()!!.size)
    }
}
