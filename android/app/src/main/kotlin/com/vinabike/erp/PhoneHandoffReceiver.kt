package com.vinabike.erp

import android.app.KeyguardManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * «Seguir en el celular» en un celular vinculado que aceptó «Abrir sola»
 * (`phone_links.opens`, 20261222200000). El servidor manda sólo los datos: el aviso y la
 * pantalla los pone esta clase, con la app abierta, en segundo plano o cerrada.
 *
 * · Con el teléfono en uso la abre al tiro, si la persona dio «Mostrar sobre otras apps»:
 *   sin ese permiso Android no deja que una app se abra desde el segundo plano.
 * · Bloqueado, suena, se enciende, y la tarea está adelante al desbloquearlo.
 * · Si no se pudo, queda el aviso de siempre, que se abre al tocarlo.
 */
class PhoneHandoffReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getStringExtra("kind") != "phone_handoff") return
        if (intent.getStringExtra("opens") != "1") return
        val route = intent.getStringExtra("route") ?: return
        val task = Task(
            route = route,
            title = intent.getStringExtra("title") ?: "Foto de la bici",
            body = intent.getStringExtra("body") ?: "Seguir en el celular",
            tag = intent.getStringExtra("tag") ?: route,
        )
        val app = context.applicationContext
        val inUse = inUse(app)
        if (inUse && Settings.canDrawOverlays(app)) {
            opened = null
            app.startActivity(opens(app, task))
            notify(app, task, Alert.QUIET)
            // Android no dice si lo bloqueó: si en un rato no abrió, suena.
            val broadcast = goAsync()
            Handler(Looper.getMainLooper()).postDelayed({
                if (opened != route) notify(app, task, Alert.RINGS)
                broadcast.finish()
            }, WAIT_FOR_IT)
        } else {
            notify(app, task, if (inUse) Alert.RINGS else Alert.WAKES)
        }
    }

    private enum class Alert {
        /**
         * La tarea ya se está abriendo: queda arriba unos segundos, sin sonar. Google
         * atrasa los avisos urgentes de una app que en 7 días no muestra nada al
         * recibirlos (firebase.google.com/docs/cloud-messaging/android-message-priority).
         */
        QUIET,
        RINGS,

        /**
         * Enciende el teléfono y deja la tarea adelante. Sólo si ya estaba bloqueado: con
         * él en uso, Android lo encendería de nuevo cuando la persona, que no quiso
         * abrirla, apaga la pantalla (visto en Android 16, 2026-12-22).
         */
        WAKES,
    }

    private class Task(val route: String, val title: String, val body: String, val tag: String)

    /** Encendido y desbloqueado. */
    private fun inUse(context: Context): Boolean =
        (context.getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isInteractive == true &&
            !isLocked(context)

    private fun notify(context: Context, task: Task, alert: Alert) {
        val notifications = NotificationManagerCompat.from(context)
        if (!notifications.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, "Tareas del computador", NotificationManager.IMPORTANCE_HIGH)
                    .apply { enableVibration(true) },
            )
        }
        val open = PendingIntent.getActivity(
            context,
            task.tag.hashCode(),
            opens(context, task),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(task.title)
            .setContentText(task.body)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setSilent(alert == Alert.QUIET)
            .setTimeoutAfter(if (alert == Alert.QUIET) WHILE_IT_OPENS else NO_LONGER_NEWS)
            .setContentIntent(open)
            .apply { if (alert == Alert.WAKES) setFullScreenIntent(open, true) }
            .build()
        runCatching {
            if (alert == Alert.QUIET) {
                notifications.notify(task.tag, OPENING, notification)
            } else {
                notifications.cancel(task.tag, OPENING)
                notifications.notify(task.tag, WAITING, notification)
            }
        }
    }

    companion object {
        private const val CHANNEL = "phone_handoff"
        private const val EXTRA_TAG = "phone_handoff_tag"
        private const val EXTRA_ROUTE = "phone_handoff_route"
        private const val WAITING = 0
        private const val OPENING = 1
        private const val WAIT_FOR_IT = 3_000L
        private const val WHILE_IT_OPENS = 10_000L

        /** Pasado esto en el computador ya nadie la espera. */
        private const val NO_LONGER_NEWS = 10 * 60 * 1_000L

        private var opened: String? = null
        private var shown: String? = null

        private fun isLocked(context: Context): Boolean =
            (context.getSystemService(Context.KEYGUARD_SERVICE) as? KeyguardManager)?.isKeyguardLocked == true

        private fun opens(context: Context, task: Task): Intent =
            Intent(Intent.ACTION_VIEW, Uri.parse("vinabike://app/open?route=${Uri.encode(task.route)}"))
                .setClass(context, MainActivity::class.java)
                .putExtra(EXTRA_TAG, task.tag)
                .putExtra(EXTRA_ROUTE, task.route)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

        /** La app abrió lo que trae [intent]. */
        fun arrived(context: Context, intent: Intent?) {
            opened = intent?.getStringExtra(EXTRA_ROUTE) ?: return
            shown = intent.getStringExtra(EXTRA_TAG)
            seen(context)
        }

        /**
         * La tarea está a la vista: su aviso ya no hace falta. Bloqueado se queda: es lo
         * que suena y lo que dice por qué se encendió.
         */
        fun seen(context: Context) {
            val tag = shown ?: return
            if (isLocked(context)) return
            shown = null
            NotificationManagerCompat.from(context).cancel(tag, WAITING)
        }
    }
}
