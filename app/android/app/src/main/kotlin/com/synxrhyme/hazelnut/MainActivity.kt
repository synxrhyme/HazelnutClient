package com.synxrhyme.hazelnut

import android.os.Bundle
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        installSplashScreen()  // VOR super.onCreate()!
        super.onCreate(savedInstanceState)
    }

    // Gegenstück: device_key_service.dart
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        // Eigene Queue: der Keystore ist langsam, und nacheinander entsteht nie ein zweiter Schlüssel
        MethodChannel(messenger, "hazelnut/device_key", StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                try {
                    val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                    when (call.method) {
                        "sign" -> {
                            if (!keyStore.containsAlias(DEVICE_KEY)) createDeviceKey()
                            val signature = Signature.getInstance("SHA256withECDSA").run {
                                initSign(keyStore.getKey(DEVICE_KEY, null) as PrivateKey)
                                update(call.arguments as ByteArray)
                                sign()
                            }
                            result.success(mapOf(
                                "publicKey" to keyStore.getCertificate(DEVICE_KEY).publicKey.encoded,
                                "signature" to signature,
                            ))
                        }
                        "delete" -> {
                            keyStore.deleteEntry(DEVICE_KEY)
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("KEYSTORE", e.message, null)
                }
            }
    }

    private fun createDeviceKey() {
        KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore").run {
            initialize(
                KeyGenParameterSpec.Builder(DEVICE_KEY, KeyProperties.PURPOSE_SIGN)
                    .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
                    .setDigests(KeyProperties.DIGEST_SHA256)
                    .build()
            )
            generateKeyPair()
        }
    }

    private companion object {
        const val DEVICE_KEY = "hazelnut_device_key"
    }
}
