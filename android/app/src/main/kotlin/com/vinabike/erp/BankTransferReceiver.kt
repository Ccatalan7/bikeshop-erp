package com.vinabike.erp

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject
import java.net.HttpURLConnection
import java.util.concurrent.Executors

/**
 * Llegó una transferencia y el ERP propone de qué venta es: el aviso trae «Confirmar» y
 * «Revisar» (dueño, 2026-12-30). El servidor manda sólo los datos; el aviso lo pone esta
 * clase, con la app abierta, en segundo plano o cerrada.
 *
 * Nada queda anotado hasta que alguien toca «Confirmar». Cuando otra persona la contesta
 * primero, este aviso lo dice y se apaga.
 */
class BankTransferReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getStringExtra("kind") != "bank_transfer") return
        val transfer = BankTransfer.of(intent) ?: return
        val app = context.applicationContext
        if (intent.getStringExtra("step") == "done") {
            // Sólo donde todavía se ve: a quien ya lo descartó no se le muestra de nuevo.
            if (BankTransferNotice.isShown(app, transfer)) BankTransferNotice.close(app, transfer, transfer.body)
        } else {
            // Suena una vez. Cuando aparece su venta, el mismo aviso cambia callado.
            BankTransferNotice.show(app, transfer, transfer.body, rings = intent.getStringExtra("sound") == "1")
        }
    }
}

/**
 * «Confirmar», sin abrir la app: el servidor anota el pago con la clave que venía en ese
 * aviso, que sirve una vez y sólo para esa venta (`bank_notice_confirm_v1`).
 */
class BankTransferAnswer : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val transfer = BankTransfer.of(intent) ?: return
        val app = context.applicationContext
        BankTransferNotice.show(app, transfer, "Anotando…", rings = false, waits = true)
        val broadcast = goAsync()
        answers.execute {
            try {
                val answer = ErpServer.ask(
                    app,
                    "bank_notice_confirm_v1",
                    JSONObject().put("p_notice_id", transfer.id).put("p_key", transfer.key),
                )
                val said = answer?.takeIf { it.first == HttpURLConnection.HTTP_OK }?.let { (_, body) ->
                    runCatching { JSONObject(body) }.getOrNull()
                }
                val words = said?.optString("words").orEmpty()
                val state = said?.optString("state")
                when {
                    // Puede haberse anotado y perdido sólo la respuesta: el mismo botón otra vez
                    // contesta lo mismo, sin anotar dos veces.
                    answer == null ->
                        BankTransferNotice.show(app, transfer, "Sin conexión · falta confirmar", rings = true)
                    state == "noted" || state == "already" ->
                        BankTransferNotice.close(app, transfer, words.ifEmpty { "Pago anotado" })
                    // Alguien tenía tomada esa venta: el botón sigue sirviendo.
                    state == "retry" ->
                        BankTransferNotice.show(app, transfer, words, rings = true)
                    said != null ->
                        BankTransferNotice.show(
                            app,
                            transfer.withoutKey(),
                            words.ifEmpty { "Hay que revisarla" },
                            rings = true,
                        )
                    else ->
                        BankTransferNotice.show(app, transfer, "No se pudo anotar", rings = true)
                }
            } finally {
                broadcast.finish()
            }
        }
    }

    private companion object {
        val answers = Executors.newSingleThreadExecutor()
    }
}

/** Una transferencia, con lo que trae su aviso. */
internal class BankTransfer(
    val id: String,
    val title: String,
    val body: String,
    /** El banco y la hora. */
    val detail: String,
    val route: String,
    val tag: String,
    /** Sin ella no hay «Confirmar»: falta decir de qué venta es. */
    val key: String?,
) {
    fun withoutKey() = BankTransfer(id, title, body, detail, route, tag, null)

    fun putInto(intent: Intent): Intent = intent
        .putExtra("notice_id", id)
        .putExtra("title", title)
        .putExtra("body", body)
        .putExtra("detail", detail)
        .putExtra("route", route)
        .putExtra("tag", tag)
        .putExtra("key", key)

    companion object {
        fun of(intent: Intent): BankTransfer? {
            val id = intent.getStringExtra("notice_id") ?: return null
            return BankTransfer(
                id = id,
                title = intent.getStringExtra("title") ?: return null,
                body = intent.getStringExtra("body").orEmpty(),
                detail = intent.getStringExtra("detail").orEmpty(),
                route = intent.getStringExtra("route") ?: return null,
                tag = intent.getStringExtra("tag") ?: "bank-transfer-$id",
                key = intent.getStringExtra("key")?.ifEmpty { null },
            )
        }
    }
}

internal object BankTransferNotice {
    private const val CHANNEL = "bank_transfers"
    private const val ID = 0

    /** Contestada, queda un rato a la vista por si se quiere abrir la venta. */
    private const val AFTER_IT = 30 * 60 * 1_000L

    fun show(context: Context, transfer: BankTransfer, line: String, rings: Boolean, waits: Boolean = false) {
        val lines = listOf(line, transfer.detail).filter { it.isNotEmpty() }.joinToString("\n")
        val notice = notice(context, transfer)
            .setContentText(line)
            .setStyle(NotificationCompat.BigTextStyle().bigText(lines))
            .setSilent(!rings)
            // Abrirla no es contestarla: se queda hasta que alguien la conteste o la descarte.
            .setAutoCancel(false)
        if (waits) {
            notice.setProgress(0, 0, true)
        } else {
            if (transfer.key != null) notice.addAction(confirm(context, transfer))
            notice.addAction(0, "Revisar", opens(context, transfer))
        }
        post(context, transfer, notice)
    }

    /** Ya tiene respuesta: lo dice sin sonar, y se va solo. Sin nada que decir, se va al tiro. */
    fun close(context: Context, transfer: BankTransfer, line: String) {
        if (line.isEmpty()) {
            NotificationManagerCompat.from(context).cancel(transfer.tag, ID)
            return
        }
        post(
            context,
            transfer,
            notice(context, transfer).setContentText(line).setSilent(true).setTimeoutAfter(AFTER_IT),
        )
    }

    fun isShown(context: Context, transfer: BankTransfer): Boolean =
        context.getSystemService(NotificationManager::class.java)
            ?.activeNotifications?.any { it.tag == transfer.tag } == true

    private fun notice(context: Context, transfer: BankTransfer) =
        NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(transfer.title)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setAutoCancel(true)
            .setContentIntent(opens(context, transfer))

    /** Con el teléfono bloqueado, Android pide desbloquearlo antes de anotar. */
    private fun confirm(context: Context, transfer: BankTransfer): NotificationCompat.Action =
        NotificationCompat.Action.Builder(
            0,
            "Confirmar",
            PendingIntent.getBroadcast(
                context,
                transfer.tag.hashCode(),
                transfer.putInto(Intent(context, BankTransferAnswer::class.java)),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            ),
        ).setAuthenticationRequired(true).build()

    private fun opens(context: Context, transfer: BankTransfer): PendingIntent = PendingIntent.getActivity(
        context,
        transfer.tag.hashCode(),
        Intent(Intent.ACTION_VIEW, Uri.parse("vinabike://app/open?route=${Uri.encode(transfer.route)}"))
            .setClass(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun post(context: Context, transfer: BankTransfer, notice: NotificationCompat.Builder) {
        val notifications = NotificationManagerCompat.from(context)
        if (!notifications.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            notifications.createNotificationChannel(
                NotificationChannel(CHANNEL, "Transferencias", NotificationManager.IMPORTANCE_HIGH)
                    .apply { enableVibration(true) },
            )
        }
        runCatching { notifications.notify(transfer.tag, ID, notice.build()) }
    }
}
