package com.timberpile.boorusama

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.FileNotFoundException
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import org.json.JSONObject

internal class Rule34VideoSessionChannel(context: Context, messenger: BinaryMessenger) {
    private val directory = File(context.noBackupFilesDir, "rule34video_sessions")

    init {
        MethodChannel(
            messenger,
            "boorusama/rule34video_session",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            val credentials = call.method in listOf("loadCredentials", "saveCredentials", "removeCredentials")
            if (!credentials && call.method !in listOf("load", "save", "remove")) {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val profileId = when (call.method) {
                "save", "saveCredentials" -> call.argument<String>("profileId")
                else -> call.arguments as? String
            }
            if (profileId == null || !profileIdPattern.matches(profileId)) {
                result.error("PROFILE", "Invalid Rule34Video profile", null)
                return@setMethodCallHandler
            }
            val suffix = if (credentials) "credentials" else "session"
            val binding = if (credentials) "credentials:$profileId" else profileId
            val file = AtomicFile(File(directory, "$profileId.$suffix"))
            try {
                when (call.method) {
                    "load" -> result.success(read(file, binding, cookieNames + "accountId"))
                    "loadCredentials" -> result.success(read(file, binding, credentialNames))
                    "saveCredentials" -> {
                        val fields = credentialNames.associateWith { name ->
                            requireNotNull(call.argument<String>(name)).also {
                                require(it.length in 1..512)
                            }
                        }
                        require(accountIdPattern.matches(fields.getValue("accountId")))
                        write(file, binding, fields)
                        result.success(null)
                    }
                    "save" -> {
                        val fields = cookieNames.associateWith { name ->
                            requireNotNull(call.argument<String>(name)).also {
                                require(cookieValuePattern.matches(it))
                            }
                        }
                        val accountId = requireNotNull(call.argument<String>("accountId"))
                        require(accountIdPattern.matches(accountId))
                        write(file, profileId, fields + ("accountId" to accountId))
                        result.success(null)
                    }
                    "remove", "removeCredentials" -> {
                        file.delete()
                        check(!file.baseFile.exists())
                        result.success(null)
                    }
                }
            } catch (_: Exception) {
                result.error("SESSION_IO", "Rule34Video session storage is unavailable", null)
            }
        }

    }

    private fun read(file: AtomicFile, profileId: String, names: List<String>): Map<String, String>? {
        val bytes = try {
            file.openRead().use { input ->
                require(input.available() in (nonceSize + 16)..32768)
                input.readBytes()
            }
        } catch (_: FileNotFoundException) {
            return null
        }
        val cipher = Cipher.getInstance(transformation)
        cipher.init(
            Cipher.DECRYPT_MODE,
            secretKey(create = false),
            GCMParameterSpec(128, bytes, 0, nonceSize),
        )
        cipher.updateAAD(associatedData(profileId))
        val values = JSONObject(cipher.doFinal(bytes, nonceSize, bytes.size - nonceSize).toString(Charsets.UTF_8))
        return names.associateWith(values::getString)
    }

    private fun write(file: AtomicFile, profileId: String, fields: Map<String, String>) {
        val cipher = Cipher.getInstance(transformation)
        cipher.init(Cipher.ENCRYPT_MODE, secretKey(create = true))
        cipher.updateAAD(associatedData(profileId))
        check(cipher.iv.size == nonceSize)
        val encrypted = cipher.doFinal(JSONObject(fields).toString().toByteArray(Charsets.UTF_8))
        val output = file.startWrite()
        try {
            output.write(cipher.iv)
            output.write(encrypted)
            file.finishWrite(output)
        } catch (error: Exception) {
            file.failWrite(output)
            throw error
        }
    }

    private fun associatedData(profileId: String) =
        "Rule34Video session 1:$profileId".toByteArray(Charsets.UTF_8)

    private fun secretKey(create: Boolean): SecretKey {
        val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        val existing = keyStore.getKey(keyAlias, null)
        if (existing is SecretKey) return existing
        check(create && existing == null)
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder(
                    keyAlias,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setKeySize(256)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .build(),
            )
            generateKey()
        }
    }

    private companion object {
        const val memberCookie = "__Host-kt_member_v2"
        val cookieNames = listOf(memberCookie, "PHPSESSID", "csrf_token")
        val credentialNames = listOf("username", "password", "accountId")
        val profileIdPattern = Regex("[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}")
        val accountIdPattern = Regex("[1-9][0-9]{0,19}")
        val cookieValuePattern = Regex("[\\x21\\x23-\\x2b\\x2d-\\x3a\\x3c-\\x5b\\x5d-\\x7e]{1,4096}")
        const val keyAlias = "boorusama.rule34video.sessions.v1"
        const val transformation = "AES/GCM/NoPadding"
        const val nonceSize = 12
    }
}
