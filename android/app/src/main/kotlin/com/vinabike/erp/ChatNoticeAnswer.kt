package com.vinabike.erp

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.RemoteInput
import org.json.JSONObject
import java.net.HttpURLConnection
import java.util.UUID
import java.util.concurrent.Executors

/**
 * «Responder» y «Marcar como leído» en el aviso de un chat, sin abrir la app: contesta la función
 * `chat-notice-answer` con la clave que venía en ese aviso, que es de esa persona y sólo para ese chat.
 *
 * Lo que alguien escribe no se pierde: hasta que sale se ve en el aviso, y si no pudo, espera ahí con
 * «Reintentar» o en el chat al abrirlo (`AndroidChatNotices.takeUnsent`).
 */
class ChatNoticeAnswer : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        val notice = ChatNotice.of(intent::getStringExtra) ?: return
        when (intent.action) {
            LET_GO -> ChatNotices.letGo(app, notice.chat)

            READ -> {
                ChatNotices.read(app, notice.chat, notice.sequence)
                inBackground {
                    val said = ask(app, notice)
                    if (said.state != "read") ChatNotices.putBack(app, notice, said.words ?: "No se pudo marcar")
                }
            }

            REPLY -> {
                val text = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(TEXT)?.toString()?.trim()
                // Sin texto, el mismo aviso otra vez: Android deja el campo girando hasta que cambia.
                if (text.isNullOrEmpty()) ChatNotices.repeat(app, notice) else send(app, notice, ChatReply.new(text))
            }

            RETRY -> ChatNotices.unsent(app, notice.chat)?.let { send(app, notice, it) }
        }
    }

    private fun send(app: Context, notice: ChatNotice, reply: ChatReply) {
        ChatNotices.replying(app, notice, reply.going())
        inBackground {
            val said = ask(app, notice, reply)
            val words = said.words ?: "No se envió"
            when (said.state) {
                "sent" -> ChatNotices.replied(app, notice)
                // No salió: otra vez es otro envío.
                "failed" -> ChatNotices.replying(app, notice, reply.stopped(words, isNew = true))
                // Puede haber salido y perdido sólo la respuesta: el mismo envío contesta lo mismo.
                null -> ChatNotices.replying(app, notice, reply.stopped(words))
                else -> ChatNotices.replying(app, notice, reply.stopped(words, canRetry = false))
            }
        }
    }

    /** Lo que contestó el servidor. Sin [state], no se sabe. */
    private class Said(val state: String?, val words: String?)

    private fun ask(app: Context, notice: ChatNotice, reply: ChatReply? = null): Said {
        val question = JSONObject().put("key", notice.key)
        if (reply != null) question.put("reply_id", reply.id).put("text", reply.text)
        val (code, body) = ErpServer.post(app, ANSWER, question) ?: return Said(null, "Sin conexión")
        val said = if (code == HttpURLConnection.HTTP_OK) runCatching { JSONObject(body) }.getOrNull() else null
        return Said(said?.optString("state")?.ifEmpty { null }, said?.optString("words")?.ifEmpty { null })
    }

    private fun inBackground(work: () -> Unit) {
        val broadcast = goAsync()
        answers.execute {
            try {
                work()
            } finally {
                broadcast.finish()
            }
        }
    }

    internal companion object {
        private const val REPLY = "com.vinabike.erp.chat.REPLY"
        private const val RETRY = "com.vinabike.erp.chat.RETRY"
        private const val READ = "com.vinabike.erp.chat.READ"
        private const val LET_GO = "com.vinabike.erp.chat.LET_GO"
        private const val TEXT = "text"

        /** Al lado de la base, como las que llama la app (`supabase_functions_region.dart`). */
        private const val ANSWER = "functions/v1/chat-notice-answer?forceFunctionRegion=sa-east-1"

        private val answers = Executors.newCachedThreadPool()

        /** Los botones de [notice], según en qué quedó lo que se contestó. */
        fun addButtons(context: Context, builder: NotificationCompat.Builder, notice: ChatNotice, reply: ChatReply?) {
            // Al descartarlo se va también lo que no salió.
            if (reply != null) builder.setDeleteIntent(tap(context, LET_GO, notice))
            if (notice.key == null) return
            if (reply != null) {
                if (reply.canRetry) builder.addAction(0, "Reintentar", tap(context, RETRY, notice))
                return
            }
            builder.addAction(
                NotificationCompat.Action.Builder(0, "Responder", tap(context, REPLY, notice, isWritten = true))
                    .addRemoteInput(RemoteInput.Builder(TEXT).setLabel("Mensaje").build())
                    .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
                    .setShowsUserInterface(false)
                    // Las respuestas que propone Android salen con un toque: aquí le llegan a un cliente.
                    .setAllowGeneratedReplies(false)
                    .setAuthenticationRequired(true)
                    .build(),
            )
            builder.addAction(
                NotificationCompat.Action.Builder(0, "Marcar como leído", tap(context, READ, notice))
                    .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ)
                    .setShowsUserInterface(false)
                    .build(),
            )
        }

        private fun tap(context: Context, action: String, notice: ChatNotice, isWritten: Boolean = false): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                0,
                // Con el chat en su dirección, el botón de uno no puede quedarse con los datos de otro.
                notice.putInto(Intent(action, Uri.fromParts("chat", notice.chat, null), context, ChatNoticeAnswer::class.java)),
                PendingIntent.FLAG_UPDATE_CURRENT or
                    // Android escribe ahí lo que la persona contestó.
                    if (isWritten && Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                        PendingIntent.FLAG_MUTABLE
                    } else if (isWritten) {
                        0
                    } else {
                        PendingIntent.FLAG_IMMUTABLE
                    },
            )
    }
}

/** Lo que alguien contestó desde un aviso y todavía no sale. */
internal class ChatReply private constructor(
    /** El mismo en cada intento de un envío: tocarlo dos veces es un solo mensaje. */
    val id: String,
    val text: String,
    val at: Long,
    /** En qué quedó. */
    val words: String,
    /** Desde cuándo se está enviando. Cero si no. */
    private val going: Long,
    val canRetry: Boolean,
) {
    val isGoing get() = going > 0

    fun going() = ChatReply(id, text, at, "Enviando…", System.currentTimeMillis(), canRetry = false)

    fun stopped(words: String, canRetry: Boolean = true, isNew: Boolean = false) =
        ChatReply(if (isNew) newId() else id, text, at, words, 0, canRetry)

    fun written(): String = JSONObject()
        .put("id", id).put("text", text).put("at", at).put("words", words)
        .put("going", going).put("retry", canRetry)
        .toString()

    companion object {
        /** Más que lo que se espera al servidor: si sigue enviando, Android cerró la app en el camino. */
        private const val TOO_LONG = 30_000L

        private fun newId() = UUID.randomUUID().toString()

        fun new(text: String) = ChatReply(newId(), text, System.currentTimeMillis(), "", 0, canRetry = false)

        fun read(written: String?): ChatReply? = try {
            written?.let(::JSONObject)?.run {
                ChatReply(getString("id"), getString("text"), getLong("at"), getString("words"), getLong("going"), getBoolean("retry"))
            }?.let {
                if (it.isGoing && System.currentTimeMillis() - it.going > TOO_LONG) it.stopped("No se sabe si salió") else it
            }
        } catch (_: Exception) {
            null
        }
    }
}
