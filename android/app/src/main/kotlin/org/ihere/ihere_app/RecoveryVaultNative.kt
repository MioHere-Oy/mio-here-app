package org.ihere.ihere_app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.security.GeneralSecurityException
import java.util.concurrent.Executors
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class RecoveryVaultNative(context: Context) {
    private val file = AtomicFile(File(context.noBackupFilesDir, "device-recovery-v1.bin"))
    private val worker = Executors.newSingleThreadExecutor()
    private val handler = Handler(Looper.getMainLooper())
    private val alias = "MioHere.DeviceRecovery.V1"
    private val magic = byteArrayOf(0x4d, 0x48, 0x56, 1)
    private fun key(create: Boolean): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = store.getKey(alias, null)
        if (existing != null) return existing as SecretKey
        if (!create) throw GeneralSecurityException("Recovery key unavailable")
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setKeySize(256).setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setRandomizedEncryptionRequired(true).build())
        return generator.generateKey()
    }
    private fun read(): String? {
        val backup = File(file.baseFile.path + ".bak")
        if (!file.baseFile.exists() && !backup.exists()) return null
        if (file.baseFile.length() > 1048608 || backup.length() > 1048608) throw GeneralSecurityException()
        val bytes = file.readFully()
        if (bytes.size < 32 || !bytes.copyOfRange(0, 4).contentEquals(magic)) throw GeneralSecurityException()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, bytes.copyOfRange(4, 16)))
        cipher.updateAAD(magic)
        return cipher.doFinal(bytes, 16, bytes.size - 16).toString(Charsets.UTF_8)
    }
    private fun write(value: String) {
        val data = value.toByteArray(Charsets.UTF_8)
        if (data.size > 1048576) throw GeneralSecurityException()
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key(true)); cipher.updateAAD(magic)
        if (cipher.iv.size != 12) throw GeneralSecurityException()
        val encrypted = magic + cipher.iv + cipher.doFinal(data)
        val stream = file.startWrite()
        try { stream.write(encrypted); file.finishWrite(stream) }
        catch (error: Exception) { file.failWrite(stream); throw error }
    }
    fun install(channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            worker.execute {
                try {
                    val value: Any? = when (call.method) {
                        "read" -> read()
                        "write" -> { write(call.argument<String>("value") ?: throw IllegalArgumentException()); null }
                        else -> throw IllegalArgumentException()
                    }
                    handler.post { result.success(value) }
                } catch (error: Exception) {
                    // Never include plaintext credentials or system exception details.
                    handler.post { result.error("RECOVERY_VAULT", "Saved recovery credentials are unavailable", null) }
                }
            }
        }
    }
    fun close() { worker.shutdown() }
}
