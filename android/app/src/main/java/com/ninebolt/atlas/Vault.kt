package com.ninebolt.atlas

import android.util.Base64
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.Mac
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/**
 * End-to-end encrypted saves, the same bytes as Atlas on iPhone, iPad, Mac, Windows and the web:
 * vault id = SHA-256("atlas-vault:" + secret), key = PBKDF2-SHA256(secret, "atlas-sync-v1", 150000),
 * data = base64url(iv[12] + AES-256-GCM ciphertext + tag). Everything here runs off the main thread.
 */
object Vault {
    private const val SERVER = "https://atlas-sync.browser-atlas.workers.dev"

    class Key(val code: String, val id: String, val bytes: ByteArray)
    class Reply(val status: Int, val body: JSONObject?)

    fun secret(name: String, pass: String) = "u:" + name.trim().lowercase() + "\n" + pass

    private val cache = HashMap<String, Key>()

    @Synchronized
    fun keyFor(code: String): Key {
        cache[code]?.let { return it }
        val c = if (code.startsWith("u:")) code else code.uppercase().filter { it in 'A'..'Z' || it in '0'..'9' }
        val pw = c.toByteArray(Charsets.UTF_8)
        val id = MessageDigest.getInstance("SHA-256").digest("atlas-vault:$c".toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        // PBKDF2-HMAC-SHA256, one 32-byte block, reusing buffers so 150k rounds make no garbage.
        val mac = Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(pw, "HmacSHA256")) }
        mac.update("atlas-sync-v1".toByteArray(Charsets.UTF_8))
        mac.update(byteArrayOf(0, 0, 0, 1))
        val u = mac.doFinal()
        val k = u.clone()
        for (i in 1 until 150000) {
            mac.update(u); mac.doFinal(u, 0)
            for (j in 0 until 32) k[j] = (k[j].toInt() xor u[j].toInt()).toByte()
        }
        return Key(code, id, k).also { cache[code] = it }
    }

    fun seal(o: JSONObject, k: Key): String {
        val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, SecretKeySpec(k.bytes, "AES"), GCMParameterSpec(128, iv))
        val ct = c.doFinal(o.toString().toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(iv + ct, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
    }

    fun unseal(data: String, k: Key): JSONObject {
        val all = Base64.decode(data, Base64.URL_SAFE or Base64.NO_PADDING or Base64.NO_WRAP)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, SecretKeySpec(k.bytes, "AES"), GCMParameterSpec(128, all, 0, 12))
        return JSONObject(String(c.doFinal(all, 12, all.size - 12), Charsets.UTF_8))
    }

    fun get(id: String) = send("GET", id, null)
    fun put(id: String, data: String, updated: Long) = send("PUT", id, JSONObject().put("data", data).put("updated", updated).toString())

    private fun send(method: String, id: String, body: String?): Reply = try {
        val conn = URL("$SERVER/v1/vault/$id").openConnection() as HttpURLConnection
        conn.requestMethod = method
        conn.connectTimeout = 15000; conn.readTimeout = 20000
        conn.useCaches = false
        conn.setRequestProperty("Cache-Control", "no-store")
        if (body != null) {
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "application/json")
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
        }
        val status = conn.responseCode
        val text = (if (status < 400) conn.inputStream else conn.errorStream)?.bufferedReader()?.use { it.readText() } ?: ""
        conn.disconnect()
        Reply(status, runCatching { JSONObject(text) }.getOrNull())
    } catch (e: Exception) { Reply(0, null) }
}
