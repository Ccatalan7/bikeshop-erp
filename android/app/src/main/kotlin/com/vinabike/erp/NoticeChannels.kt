package com.vinabike.erp

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.Context
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationManagerCompat

/**
 * Los canales de los avisos: ahí guarda Android si suenan, y con qué.
 *
 * No deja cambiarle el sonido a uno ya creado. Por eso el de los chats lleva el suyo en el nombre: al
 * elegir otro en Configuración nace uno nuevo y el de antes se borra, y en los ajustes del teléfono se
 * ve uno solo.
 *
 * Hasta el 2026-12-30 todo iba a [SILENT], creado sin sonido porque la app abierta pone el suyo: con
 * ella cerrada, un chat vibraba y no sonaba.
 */
internal object NoticeChannels {
    private const val STORE = "notice_settings"
    private const val SOUND = "sound"
    private const val VIBRATES = "vibrates"
    private const val CHATS_ON = "chats"

    private const val CHATS = "chats."

    /** A éste manda el servidor lo que dibuja Firebase: pedidos, nóminas, pendientes. Queda sólo si no debe sonar. */
    private const val SILENT = "chat_messages"

    /** Y si [SILENT] no está, Firebase usa éste (`AndroidManifest.xml`), que suena como el teléfono. */
    private const val OTHERS = "erp_notices"

    /**
     * Lo que la persona eligió en Configuración (`NotificationService`). [sound]: el archivo en `res/raw`,
     * que son los mismos de la app; vacío, sin sonido.
     */
    @Synchronized
    fun choose(context: Context, sound: String, vibrates: Boolean, chats: Boolean) {
        settings(context).edit().putString(SOUND, sound).putBoolean(VIBRATES, vibrates).putBoolean(CHATS_ON, chats).apply()
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        forChats(context)
        val (stays, leaves) = if (sound.isEmpty()) SILENT to OTHERS else OTHERS to SILENT
        create(
            context,
            NotificationChannel(stays, "Otros avisos", importance(context, leaves)).apply {
                description = "Pedidos, nóminas y pendientes"
                enableVibration(true)
                if (stays == SILENT) setSound(null, null)
            },
        )
        delete(context, listOf(leaves))
    }

    /** Si la persona no apagó los mensajes en este teléfono. */
    fun areChatsOn(context: Context): Boolean = settings(context).getBoolean(CHATS_ON, true)

    fun vibrates(context: Context): Boolean = settings(context).getBoolean(VIBRATES, true)

    /** El de los chats, por su nombre: su número cambia en cada versión de la app. */
    fun sound(context: Context): Uri? = settings(context).getString(SOUND, null)?.ifEmpty { null }
        ?.let { Uri.parse("android.resource://${context.packageName}/raw/$it") }

    /** El canal de un chat. Recién actualizada, y hasta que se abra, la app no ha dicho qué se eligió: sigue el de antes. */
    @Synchronized
    fun forChats(context: Context): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return SILENT
        val chosen = settings(context).getString(SOUND, null)
        val id = if (chosen == null) SILENT else CHATS + chosen.ifEmpty { "none" } + if (vibrates(context)) "" else ".still"
        val notifications = NotificationManagerCompat.from(context)
        val former = notifications.notificationChannels.map { it.id }.filter { it.startsWith(CHATS) && it != id }
        if (notifications.getNotificationChannel(id) == null) {
            create(
                context,
                NotificationChannel(id, "Mensajes de chat", importance(context, former.firstOrNull() ?: SILENT)).apply {
                    description = "Clientes, proveedores y el equipo"
                    enableVibration(vibrates(context))
                    setSound(sound(context), aloud)
                },
            )
        }
        delete(context, former)
        return id
    }

    /** Lo que alguien bajó o bloqueó en los ajustes del teléfono sigue así en el que lo reemplaza. */
    @RequiresApi(Build.VERSION_CODES.O)
    private fun importance(context: Context, former: String): Int =
        NotificationManagerCompat.from(context).getNotificationChannel(former)?.importance ?: NotificationManager.IMPORTANCE_HIGH

    @RequiresApi(Build.VERSION_CODES.O)
    private fun create(context: Context, channel: NotificationChannel) =
        NotificationManagerCompat.from(context).createNotificationChannel(channel)

    /** Borrar un canal se lleva sus avisos: con uno a la vista, queda para la próxima. */
    @RequiresApi(Build.VERSION_CODES.O)
    private fun delete(context: Context, channels: List<String>) {
        val inUse = context.getSystemService(NotificationManager::class.java)?.activeNotifications.orEmpty()
            .map { it.notification.channelId }
        (channels - inUse.toSet()).forEach(NotificationManagerCompat.from(context)::deleteNotificationChannel)
    }

    private val aloud by lazy {
        AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
    }

    /** Aparte de los avisos: al cerrar la sesión el teléfono sigue como estaba. */
    private fun settings(context: Context) = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
}
