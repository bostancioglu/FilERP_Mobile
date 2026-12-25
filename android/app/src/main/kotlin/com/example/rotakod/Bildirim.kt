package com.example.rotakod

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import androidx.core.app.NotificationCompat
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** Duyuruları uygulama kapalıyken de logoyla gösterir. */
class BildirimServisi : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val baslik = message.data["baslik"]?.trim().orEmpty()
        val mesaj = message.data["mesaj"]?.trim().orEmpty()
        if (baslik.isEmpty() && mesaj.isEmpty()) return
        val kanal = BildirimKanali.onPlandakiKanal
        // Uygulama açıkken kart gösterilir; bildirim sessizce listede kalır.
        bildirimGoster(baslik.ifEmpty { "FilERP" }, mesaj, sessiz = kanal != null)
        if (kanal != null) {
            Handler(Looper.getMainLooper()).post {
                kanal.invokeMethod("mesaj", mapOf("baslik" to baslik, "mesaj" to mesaj))
            }
        }
    }

    private fun bildirimGoster(baslik: String, mesaj: String, sessiz: Boolean) {
        val yonetici = getSystemService(NotificationManager::class.java)
        yonetici.createNotificationChannel(
            NotificationChannel(KANAL, "Duyurular", NotificationManager.IMPORTANCE_HIGH),
        )
        val kimlik = (System.currentTimeMillis() and 0x7fffffff).toInt()
        val ac = Intent(this, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val bildirim = NotificationCompat.Builder(this, KANAL)
            .setSmallIcon(R.drawable.ic_bildirim)
            .setLargeIcon(BitmapFactory.decodeResource(resources, R.drawable.bildirim_logo))
            .setColor(0xFFD60620.toInt())
            .setContentTitle(baslik)
            .setContentText(mesaj)
            .setStyle(NotificationCompat.BigTextStyle().bigText(mesaj))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setSilent(sessiz)
            .setAutoCancel(true)
            .setContentIntent(
                PendingIntent.getActivity(this, 0, ac, PendingIntent.FLAG_IMMUTABLE),
            )
            .build()
        yonetici.notify(kimlik, bildirim)
    }

    private companion object {
        const val KANAL = "filerp_duyuru"
    }
}

/** Flutter ile konu aboneliği ve şifreli anahtar saklama köprüsü. */
internal class BildirimKanali(context: Context, messenger: BinaryMessenger) {
    private val kanal = MethodChannel(messenger, "filerp/bildirim")
    private val depo = AnahtarDeposu(context.applicationContext)

    init {
        kanal.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "konu" -> {
                        val ad = call.argument<String>("ad")!!
                        val firebase = FirebaseMessaging.getInstance()
                        val islem = if (call.argument<Boolean>("acik") == true) {
                            firebase.subscribeToTopic(ad)
                        } else {
                            firebase.unsubscribeFromTopic(ad)
                        }
                        islem.addOnCompleteListener { result.success(it.isSuccessful) }
                    }
                    "anahtarOku" -> result.success(depo.oku())
                    "anahtarYaz" -> {
                        depo.yaz(call.arguments as String)
                        result.success(null)
                    }
                    "anahtarSil" -> {
                        depo.sil()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("bildirim", e.javaClass.simpleName, null)
            }
        }
    }

    fun onPlanda(acik: Boolean) {
        if (acik) onPlandakiKanal = kanal
        else if (onPlandakiKanal === kanal) onPlandakiKanal = null
    }

    companion object {
        @Volatile
        var onPlandakiKanal: MethodChannel? = null
            private set
    }
}

/** Metin, Android Keystore'dan çıkmayan bir anahtarla şifrelenir. */
private class AnahtarDeposu(context: Context) {
    private val prefs = context.getSharedPreferences("filerp_bildirim", Context.MODE_PRIVATE)

    fun yaz(metin: String) {
        val cipher = Cipher.getInstance(DONUSUM).apply { init(Cipher.ENCRYPT_MODE, anahtar()) }
        val veri = cipher.iv + cipher.doFinal(metin.toByteArray())
        prefs.edit().putString(ALAN, Base64.encodeToString(veri, Base64.NO_WRAP)).commit()
    }

    fun oku(): String? {
        val kayit = prefs.getString(ALAN, null) ?: return null
        return try {
            val veri = Base64.decode(kayit, Base64.NO_WRAP)
            val cipher = Cipher.getInstance(DONUSUM)
            cipher.init(Cipher.DECRYPT_MODE, anahtar(), GCMParameterSpec(128, veri, 0, IV))
            String(cipher.doFinal(veri, IV, veri.size - IV))
        } catch (_: Exception) {
            // Başka telefondan geri yüklenen yedek burada çözülemez.
            sil()
            null
        }
    }

    fun sil() {
        prefs.edit().remove(ALAN).commit()
    }

    private fun anahtar(): SecretKey {
        val depo = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (depo.getKey(TAKMA_AD, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").run {
            init(
                KeyGenParameterSpec.Builder(
                    TAKMA_AD,
                    KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
                )
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build(),
            )
            generateKey()
        }
    }

    private companion object {
        const val ALAN = "gonderim_anahtari"
        const val TAKMA_AD = "filerp_bildirim"
        const val DONUSUM = "AES/GCM/NoPadding"
        const val IV = 12
    }
}
