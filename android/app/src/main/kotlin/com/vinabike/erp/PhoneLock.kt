package com.vinabike.erp

import android.app.Activity
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricManager.Authenticators
import android.hardware.biometrics.BiometricPrompt
import android.hardware.fingerprint.FingerprintManager
import android.os.Build
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.annotation.RequiresApi
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import java.security.PrivateKey
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/**
 * La llave con que este teléfono confirma a su dueño en el computador del taller.
 *
 * Nace en el almacén seguro de Android y no sale de ahí: ni esta app la puede leer. Firma una
 * vez por cada huella (o código del teléfono) que se pone. La base guarda sólo su mitad pública.
 *
 * Lo que se firma lo comprueba `supabase/functions/shift-session/phone_proof.ts`.
 */
class PhoneLock(private val activity: Activity) {
    interface Answer {
        fun signed(proof: Map<String, String>)

        /** `cancelled`, `lost` o `failed`. */
        fun failed(why: String)
    }

    private val store: KeyStore by lazy { KeyStore.getInstance(STORE).apply { load(null) } }
    private var asking: CancellationSignal? = null

    /** `finger` o `code`: con qué se abre. Nulo: este teléfono no puede confirmar a nadie. */
    fun kind(): String? {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return null
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val lock = activity.getSystemService(BiometricManager::class.java) ?: return null
            return when (BiometricManager.BIOMETRIC_SUCCESS) {
                lock.canAuthenticate(Authenticators.BIOMETRIC_STRONG) -> "finger"
                lock.canAuthenticate(Authenticators.DEVICE_CREDENTIAL) -> "code"
                else -> null
            }
        }
        // Antes de Android 11 una llave que firma de a una vez sólo se abre con la huella.
        @Suppress("DEPRECATION")
        val finger = activity.getSystemService(FingerprintManager::class.java)
        @Suppress("DEPRECATION")
        return if (finger?.hasEnrolledFingerprints() == true) "finger" else null
    }

    /** El número de la llave de [user] en este teléfono. */
    fun key(user: String): String? =
        store.getCertificate(alias(user))?.publicKey?.encoded?.let(::idOf)

    fun sign(
        user: String,
        fresh: Boolean,
        id: String,
        challenge: String,
        number: Int,
        title: String,
        subtitle: String,
        cancel: String,
        answer: Answer,
    ) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return answer.failed("failed")
        // Hacer la llave demora hasta un segundo.
        Thread {
            val ready = runCatching {
                if (fresh) create(user)
                val key = store.getKey(alias(user), null) as? PrivateKey ?: throw LostKey()
                Signature.getInstance("SHA256withECDSA").apply { initSign(key) }
            }
            activity.runOnUiThread {
                ready.fold(
                    onSuccess = {
                        ask(it, title, subtitle, cancel, answer) { signature ->
                            signature.update(message(id, challenge, number).toByteArray())
                            val public = store.getCertificate(alias(user)).publicKey.encoded
                            buildMap {
                                put("credential_id", idOf(public))
                                put("signature", text(signature.sign()))
                                if (fresh) put("public_key", text(public))
                            }
                        }
                    },
                    onFailure = { error ->
                        val lost = error is LostKey || error is KeyPermanentlyInvalidatedException
                        if (lost) runCatching { store.deleteEntry(alias(user)) }
                        answer.failed(if (lost) "lost" else "failed")
                    },
                )
            }
        }.start()
    }

    @RequiresApi(Build.VERSION_CODES.P)
    private fun ask(
        signature: Signature,
        title: String,
        subtitle: String,
        cancel: String,
        answer: Answer,
        proof: (Signature) -> Map<String, String>,
    ) {
        asking?.cancel()
        val signal = CancellationSignal().also { asking = it }
        val executor = activity.mainExecutor
        var told = false
        fun once(tell: () -> Unit) {
            if (told) return
            told = true
            if (asking === signal) asking = null
            tell()
        }
        val prompt = BiometricPrompt.Builder(activity)
            .setTitle(title)
            .setSubtitle(subtitle)
            .apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    setAllowedAuthenticators(
                        Authenticators.BIOMETRIC_STRONG or Authenticators.DEVICE_CREDENTIAL,
                    )
                } else {
                    setNegativeButton(cancel, executor) { _, _ ->
                        once { answer.failed("cancelled") }
                    }
                }
            }
            .build()
        prompt.authenticate(
            BiometricPrompt.CryptoObject(signature),
            signal,
            executor,
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(result: BiometricPrompt.AuthenticationResult) {
                    once {
                        runCatching { proof(result.cryptoObject!!.signature!!) }.fold(
                            onSuccess = answer::signed,
                            onFailure = { answer.failed("failed") },
                        )
                    }
                }

                override fun onAuthenticationError(code: Int, message: CharSequence?) {
                    once {
                        answer.failed(
                            when (code) {
                                BiometricPrompt.BIOMETRIC_ERROR_CANCELED,
                                BiometricPrompt.BIOMETRIC_ERROR_USER_CANCELED,
                                BiometricPrompt.BIOMETRIC_ERROR_TIMEOUT,
                                -> "cancelled"
                                else -> "failed"
                            },
                        )
                    }
                }
            },
        )
    }

    private fun create(user: String) {
        val spec = KeyGenParameterSpec.Builder(alias(user), KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setUserAuthenticationRequired(true)
            .apply {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                    // Cero: una firma por cada vez que se confirma.
                    setUserAuthenticationParameters(
                        0,
                        KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL,
                    )
                }
            }
            .build()
        KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, STORE).run {
            initialize(spec)
            generateKeyPair()
        }
    }

    private class LostKey : Exception()

    private companion object {
        const val STORE = "AndroidKeyStore"

        fun alias(user: String) = "vinabike-shop-sign-in-$user"

        /** La misma línea que comprueba `phone_proof.ts` (`androidMessage`). */
        fun message(id: String, challenge: String, number: Int) =
            "vinabike-erp/shop-sign-in/1\n$id\n$challenge\n$number"

        /** El número de la llave es la huella de la llave misma: no se elige. */
        fun idOf(public: ByteArray) =
            text(MessageDigest.getInstance("SHA-256").digest(public))

        fun text(bytes: ByteArray): String = Base64.encodeToString(
            bytes,
            Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING,
        )
    }
}
