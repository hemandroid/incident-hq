package dev.incident.android

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class KeystoreCipherTest {
    private val plain = "secret incident".toByteArray()

    @Test fun roundTrip() {
        val c = KeystoreCipher()
        assertArrayEquals(plain, c.decrypt(c.encrypt(plain)))
    }

    @Test fun ciphertextDiffersFromPlaintext() {
        assertFalse(KeystoreCipher().encrypt(plain).contentEquals(plain))
    }

    @Test fun twoEncryptionsDiffer() {
        val c = KeystoreCipher()
        assertFalse(c.encrypt(plain).contentEquals(c.encrypt(plain)))
    }
}
