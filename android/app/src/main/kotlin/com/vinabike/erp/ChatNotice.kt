package com.vinabike.erp

import android.app.ActivityManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.content.ContextCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import java.util.concurrent.atomic.AtomicBoolean

/**
 * El aviso de un chat, como el de WhatsApp (dueño, 2026-12-30: «que siempre la notificación
 * muestre el último mensaje, pero si uno aprieta el drop down que muestre toda la historia de los
 * mensajes nuevos hacia atrás»): uno por conversación, con su cara y cuántos son.
 *
 * El servidor manda sólo los datos (`chat_message_push.ts`), y cada aviso trae todo lo que hay que
 * mostrar: aquí no se junta nada. Los dibuja esta clase con la app abierta, detrás o cerrada.
 *
 * · Con la app al frente decide ella, que sabe si ese chat está a la vista
 *   (`android_chat_notices.dart`). Si en [WAIT_FOR_IT] no se hizo cargo, se muestra igual.
 * · Leído en cualquier aparato, sale de éste.
 * · Se contesta y se marca leído ahí mismo (`ChatNoticeAnswer.kt`).
 */
class ChatNoticeReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        when (intent.getStringExtra("kind")) {
            "conversation_read" -> ChatNotices.read(
                app,
                chat = intent.getStringExtra("read_conversation_id") ?: return,
                through = intent.getStringExtra("read_through_sequence")?.toLongOrNull(),
            )

            "chat_message" -> {
                val notice = ChatNotice.of(intent::getStringExtra) ?: return
                if (!isInFront(app)) {
                    ChatNotices.show(app, notice, done = hold())
                    return
                }
                // Sin retener el aviso (`goAsync`): los receptores van de a uno, y el de Flutter, que es
                // quien le avisa a la app, quedaría esperando a éste.
                Handler(Looper.getMainLooper()).postDelayed({
                    if (!ChatNotices.isTaken(notice.message)) ChatNotices.show(app, notice)
                }, WAIT_FOR_IT)
            }
        }
    }

    /**
     * Retiene el aviso mientras baja el logo de un proveedor, que es una vez por logo: desde Android 15,
     * terminado el receptor se corta la red de una app que no está a la vista
     * (developer.android.com/about/versions/15/behavior-changes-all).
     */
    private fun hold(): () -> Unit {
        val held = goAsync()
        val isOver = AtomicBoolean()
        val finish = { if (isOver.compareAndSet(false, true)) held.finish() }
        // Android da 10 segundos antes de contarlo como una app que no responde.
        Handler(Looper.getMainLooper()).postDelayed(finish, MOST_HELD)
        return finish
    }

    /** Lo mismo que mira Flutter para decidir a quién le entrega un aviso (`FlutterFirebaseMessagingUtils`). */
    private fun isInFront(context: Context): Boolean {
        if (context.getSystemService(KeyguardManager::class.java)?.isKeyguardLocked == true) return false
        return context.getSystemService(ActivityManager::class.java)?.runningAppProcesses.orEmpty().any {
            it.processName == context.packageName &&
                it.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
        }
    }

    private companion object {
        const val WAIT_FOR_IT = 2_500L
        const val MOST_HELD = 5_000L
    }
}

/** Lo que falta por leer de un chat, como llega en su aviso. */
internal class ChatNotice(
    val chat: String,
    /** El mensaje que lo hizo sonar. */
    val message: String,
    /** Su número: el mayor es el más nuevo. Cero si no viene. */
    val sequence: Long,
    val title: String,
    /** Del más antiguo al último. */
    val lines: List<Line>,
    /** Cuántos son en total: puede haber más de los que caben. */
    val unread: Int,
    val route: String,
    val photo: String?,
    /** De qué sale el tono de su cara: en la app, el de un compañero sale de su cuenta. */
    val tone: String,
    val isGroup: Boolean,
    /** Una pregunta que vuelve a sonar aunque ya se haya visto. */
    val again: Boolean,
    /** Con ella se contesta sin abrir la app (`ChatNoticeAnswer`). Sin ella no hay botones. */
    val key: String?,
    /** Lo mismo como llegó, para volver a armarlo. */
    private val sent: Map<String, String>,
) {
    class Line(val text: String, val at: Long, val who: String?)

    fun putInto(intent: Intent): Intent = intent.apply { sent.forEach { (key, value) -> putExtra(key, value) } }

    fun kept(): Bundle = Bundle().apply { sent.forEach { (key, value) -> putString(key, value) } }

    companion object {
        /** Todo menos `again`: ya sonó. */
        private val KEYS = listOf(
            "conversation_id", "message_id", "id", "message_sequence", "title", "messages", "body", "content",
            "unread", "group", "photo", "route", "counterparty_type", "sender_id", "key",
        )

        fun of(read: (String) -> String?): ChatNotice? {
            fun text(key: String) = read(key)?.trim()?.ifEmpty { null }
            val chat = text("conversation_id") ?: return null
            val lines = lines(text("messages")).ifEmpty {
                listOf(Line(text("body") ?: text("content") ?: "Mensaje nuevo", System.currentTimeMillis(), null))
            }
            val isGroup = text("group") == "1"
            val isTeam = text("counterparty_type") == "internal"
            return ChatNotice(
                chat = chat,
                message = text("message_id") ?: text("id") ?: chat,
                sequence = text("message_sequence")?.toLongOrNull() ?: 0,
                title = text("title") ?: "Mensaje nuevo",
                lines = lines,
                unread = maxOf(text("unread")?.toIntOrNull() ?: 1, lines.size),
                route = text("route")?.takeIf { it.startsWith("/") } ?: "/chat?conversation=$chat",
                photo = text("photo")?.takeIf { it.startsWith("https://") },
                tone = text("sender_id")?.takeIf { isTeam && !isGroup } ?: chat,
                isGroup = isGroup,
                again = text("again") == "1",
                key = text("key"),
                sent = KEYS.mapNotNull { key -> text(key)?.let { key to it } }.toMap(),
            )
        }

        private fun lines(json: String?): List<Line> = try {
            val all = JSONArray(json ?: "[]")
            List(all.length()) { index ->
                val line = all.getJSONObject(index)
                Line(line.getString("t"), line.getLong("at"), line.optString("w").ifEmpty { null })
            }
        } catch (_: Exception) {
            emptyList()
        }
    }
}

/** Los avisos de chats que muestra este teléfono, y el que los resume. */
internal object ChatNotices {
    private const val GROUP = "com.vinabike.erp.chats"

    /** El mismo lugar en que Firebase ponía el de antes: uno nuevo lo reemplaza. */
    private const val CHAT = 0
    private const val ALL = 1
    private const val ALL_TAG = "chats"

    private const val STORE = "chat_notices"
    private const val SHOWN = "shown."
    private const val READ = "read."

    /** Lo que se contestó desde el aviso de un chat y todavía no sale. */
    private const val REPLY = "reply."

    private const val TITLE = "vinabike.title"
    private const val LAST = "vinabike.last"
    private const val UNREAD = "vinabike.unread"
    private const val NOTICE = "vinabike.notice"

    private val taken = LinkedHashSet<String>()

    /** La app abierta se hizo cargo de ese mensaje: lo muestra ella, o el chat está a la vista. */
    @Synchronized
    fun take(message: String) {
        taken.add(message)
        if (taken.size > 100) taken.remove(taken.first())
    }

    @Synchronized
    fun isTaken(message: String): Boolean = message in taken

    /**
     * Muestra un chat, y su logo apenas baja; [done] corre al final. [quietly]: con la app al frente,
     * que ya lo dijo con su propio sonido.
     */
    fun show(context: Context, notice: ChatNotice, quietly: Boolean = false, done: () -> Unit = {}) {
        place(context, notice, quietly)
        ChatFace.fetch(context, notice.photo) { came ->
            if (came) runCatching { redraw(context, notice) }
            done()
        }
    }

    /** Uno que llegó tarde no pisa a uno más nuevo ni trae de vuelta lo que ya se leyó. */
    @Synchronized
    private fun place(context: Context, notice: ChatNotice, quietly: Boolean) {
        if (!NoticeChannels.areChatsOn(context)) return
        val marks = marks(context)
        val shown = marks.getLong(SHOWN + notice.chat, 0)
        if (notice.sequence > 0) {
            if (notice.sequence < shown) return
            if (!notice.again && notice.sequence <= marks.getLong(READ + notice.chat, 0)) return
            // El mismo otra vez, y ya lo sacaron.
            if (!notice.again && notice.sequence == shown && !isOn(context, notice.chat)) return
        }
        val isNews = notice.again || notice.sequence == 0L || notice.sequence > shown
        if (!post(context, notice, rings = isNews && !quietly)) return
        marks.edit().putLong(SHOWN + notice.chat, maxOf(shown, notice.sequence)).apply()
    }

    /** Llegó su logo: el mismo aviso, sin sonar de nuevo. */
    @Synchronized
    private fun redraw(context: Context, notice: ChatNotice) {
        val isStillIt = marks(context).getLong(SHOWN + notice.chat, 0) == notice.sequence
        if (isStillIt && isOn(context, notice.chat)) post(context, notice, rings = false)
    }

    /** Alguien leyó ese chat hasta [through]. Nulo: hasta el final. */
    @Synchronized
    fun read(context: Context, chat: String, through: Long?) {
        val marks = marks(context)
        if (through != null) {
            if (through > marks.getLong(READ + chat, 0)) marks.edit().putLong(READ + chat, through).apply()
            // Entró otro después de esa lectura: sigue sin leer.
            if (marks.getLong(SHOWN + chat, 0) > through) return
        }
        // Lo que alguien escribió y no salió se queda a la vista.
        if (marks.contains(REPLY + chat)) return
        drop(context, setOf(chat))
    }

    /** Lo que se contestó en el aviso de [notice], y en qué quedó. */
    @Synchronized
    fun replying(context: Context, notice: ChatNotice, reply: ChatReply) {
        marks(context).edit().putString(REPLY + notice.chat, reply.written()).apply()
        repeat(context, notice)
    }

    /** Salió: ese chat queda leído hasta ahí. */
    @Synchronized
    fun replied(context: Context, notice: ChatNotice) {
        marks(context).edit().remove(REPLY + notice.chat).apply()
        read(context, notice.chat, notice.sequence.takeIf { it > 0 })
        // Entró otro mientras tanto: su aviso ya no trae la respuesta.
        if (isOn(context, notice.chat)) repeat(context, notice)
    }

    /** El aviso de ese chat otra vez, sin sonar: el que se ve ahora, que puede ser más nuevo que [notice]. */
    @Synchronized
    fun repeat(context: Context, notice: ChatNotice) {
        val now = active(context).firstOrNull { it.tag == notice.chat }?.notification?.extras?.getBundle(NOTICE)
        post(context, now?.let { ChatNotice.of(it::getString) } ?: notice, rings = false)
    }

    /** No se pudo marcar leído: vuelve sin sonar, y dice por qué. */
    @Synchronized
    fun putBack(context: Context, notice: ChatNotice, words: String) {
        val marks = marks(context)
        if (marks.getLong(SHOWN + notice.chat, 0) > notice.sequence) return
        marks.edit().putLong(READ + notice.chat, notice.sequence - 1).apply()
        post(context, notice, rings = false, stillUnread = words)
    }

    fun unsent(context: Context, chat: String): ChatReply? =
        ChatReply.read(marks(context).getString(REPLY + chat, null))?.takeUnless { it.isGoing }

    /** Se descartó el aviso, con lo que no había salido. */
    fun letGo(context: Context, chat: String) = marks(context).edit().remove(REPLY + chat).apply()

    /** Se abrió ese chat en la app: lo que no salió sigue ahí, en su caja. */
    @Synchronized
    fun takeUnsent(context: Context, chat: String): String? = unsent(context, chat)?.let {
        letGo(context, chat)
        drop(context, setOf(chat))
        it.text
    }

    /** Los que ya se leyeron, según la bandeja recién traída: la señal pudo no llegar. */
    @Synchronized
    fun readAll(context: Context, through: Map<String, Long>) {
        val on = chats(context).map { it.tag }.toSet()
        for ((chat, sequence) in through) if (chat in on) read(context, chat, sequence)
    }

    @Synchronized
    fun drop(context: Context, chats: Set<String>) {
        val notifications = NotificationManagerCompat.from(context)
        val on = active(context)
        on.filter { it.tag in chats }.forEach { notifications.cancel(it.tag, it.id) }
        summarize(context, chats(context).filterNot { it.tag in chats }.map(::said))
    }

    /** Se cerró la sesión: ni avisos ni nombres de clientes en este teléfono. */
    @Synchronized
    fun forget(context: Context) {
        val known = marks(context).all.keys.map { it.substringAfter('.') }.toSet()
        drop(context, chats(context).map { it.tag }.toSet())
        runCatching {
            ShortcutManagerCompat.removeAllDynamicShortcuts(context)
            ShortcutManagerCompat.removeLongLivedShortcuts(context, known.toList())
        }
        marks(context).edit().clear().apply()
        ChatFace.forget(context)
    }

    /** Lo que pide la app abierta (`android_chat_notices.dart`). */
    fun listen(context: Context, messenger: BinaryMessenger) {
        MethodChannel(messenger, "com.vinabike.erp/chat_notices").setMethodCallHandler { call, result ->
            when (call.method) {
                "take" -> take(call.arguments as String)
                "show" -> {
                    val data = call.arguments as Map<*, *>
                    ChatNotice.of { data[it] as? String }?.let { show(context, it, quietly = true) }
                }
                "drop" -> drop(context, setOf(call.arguments as String))
                "unsent" -> return@setMethodCallHandler result.success(takeUnsent(context, call.arguments as String))
                "readAll" -> readAll(
                    context,
                    (call.arguments as Map<*, *>).entries.associate { (chat, through) ->
                        chat as String to (through as Number).toLong()
                    },
                )
                "forget" -> forget(context)
                "settings" -> {
                    val chosen = call.arguments as Map<*, *>
                    NoticeChannels.choose(
                        context,
                        sound = chosen["sound"] as String,
                        vibrates = chosen["vibrates"] as Boolean,
                        chats = chosen["chats"] as Boolean,
                    )
                }
                else -> return@setMethodCallHandler result.notImplemented()
            }
            result.success(null)
        }
    }

    /** [stillUnread]: por qué no se pudo marcar leído. */
    private fun post(context: Context, notice: ChatNotice, rings: Boolean, stillUnread: String? = null): Boolean {
        val notifications = NotificationManagerCompat.from(context)
        if (!notifications.areNotificationsEnabled()) return false
        val face = ChatFace.of(context, notice.tone, notice.title, ChatFace.kept(context, notice.photo), isMarked = true)
        val opens = opens(context, notice.route)
        val icon = IconCompat.createWithAdaptiveBitmap(face)
        val other = person(notice.chat, notice.title, icon)
        val writers = notice.lines.mapNotNull { it.who }.distinct().associateWith { who ->
            person(who, who, IconCompat.createWithAdaptiveBitmap(ChatFace.of(context, who, who, null)))
        }
        // Con esto Android lo trata como una conversación: su cara, su lugar y sus propios ajustes.
        val shortcut = ShortcutInfoCompat.Builder(context, notice.chat)
            .setShortLabel(notice.title)
            .setIsConversation()
            .setLongLived(true)
            .setPersons(writers.values.toTypedArray().ifEmpty { arrayOf(other) })
            .setIcon(icon)
            .setIntent(opens)
            .build()
        runCatching { ShortcutManagerCompat.pushDynamicShortcut(context, shortcut) }

        // Lo que se contestó va al final, y encima en qué quedó: en un chat Android no muestra otro texto.
        val reply = ChatReply.read(marks(context).getString(REPLY + notice.chat, null))
        val style = NotificationCompat.MessagingStyle(person("me", reply?.words ?: "Tú", null))
            .setGroupConversation(notice.isGroup)
        if (notice.isGroup) style.conversationTitle = notice.title
        notice.lines.forEach { style.addMessage(it.text, it.at, writers[it.who] ?: other) }
        if (reply != null) style.addMessage(reply.text, reply.at, null as Person?)
        if (stillUnread != null) style.addMessage("Sigue sin leer", System.currentTimeMillis(), person("why", stillUnread, null))

        val last = notice.lines.last()
        val builder = NotificationCompat.Builder(context, NoticeChannels.forChats(context))
            .setSmallIcon(R.drawable.ic_notice)
            .setColor(ContextCompat.getColor(context, R.color.notice_brand))
            .setStyle(style)
            .setShortcutInfo(shortcut)
            .setContentTitle(notice.title)
            .setContentText(last.text)
            .setLargeIcon(ChatFace.cut(face))
            .setNumber(notice.unread)
            .setWhen(last.at)
            .setShowWhen(true)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            // Desde Android 8 lo dice el canal; esto es para los de antes.
            .setSound(NoticeChannels.sound(context))
            .setDefaults(if (NoticeChannels.vibrates(context)) NotificationCompat.DEFAULT_VIBRATE else 0)
            .setGroup(GROUP)
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_CHILDREN)
            .setOnlyAlertOnce(!rings)
            .setSilent(!rings)
            .setAutoCancel(true)
            .setContentIntent(tap(context, notice.chat, opens))
            .addExtras(
                Bundle().apply {
                    putString(TITLE, notice.title)
                    putString(LAST, last.text)
                    putInt(UNREAD, notice.unread)
                    putBundle(NOTICE, notice.kept())
                },
            )
        ChatNoticeAnswer.addButtons(context, builder, notice, reply)
        if (runCatching { notifications.notify(notice.chat, CHAT, builder.build()) }.isFailure) return false
        val others = chats(context).filterNot { it.tag == notice.chat }.map(::said)
        summarize(context, listOf(Said(notice.title, last.text, notice.unread)) + others)
        return true
    }

    private class Said(val title: String, val last: String, val unread: Int)

    private fun said(shown: StatusBarNotification): Said = shown.notification.extras.let {
        Said(it.getString(TITLE).orEmpty(), it.getString(LAST).orEmpty(), it.getInt(UNREAD, 1))
    }

    /**
     * El que los junta. Android lo pide para mostrarlos agrupados, y donde no caben todos se ve éste.
     * Sin ninguno se va; con alguno se queda, porque sacarlo se llevaría a los demás.
     */
    private fun summarize(context: Context, chats: List<Said>) {
        val notifications = NotificationManagerCompat.from(context)
        if (chats.isEmpty()) {
            notifications.cancel(ALL_TAG, ALL)
            return
        }
        val messages = chats.sumOf { it.unread }
        val total = (if (messages == 1) "1 mensaje" else "$messages mensajes") +
            if (chats.size == 1) "" else " de ${chats.size} chats"
        val lines = NotificationCompat.InboxStyle().setBigContentTitle(total)
        chats.take(6).forEach { lines.addLine("${it.title}: ${it.last}") }
        val summary = NotificationCompat.Builder(context, NoticeChannels.forChats(context))
            .setSmallIcon(R.drawable.ic_notice)
            .setColor(ContextCompat.getColor(context, R.color.notice_brand))
            .setContentTitle(total)
            .setContentText("${chats.first().title}: ${chats.first().last}")
            .setStyle(lines)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setGroup(GROUP)
            .setGroupSummary(true)
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_CHILDREN)
            .setOnlyAlertOnce(true)
            .setAutoCancel(true)
            .setContentIntent(tap(context, ALL_TAG, opens(context, "/chat")))
            .build()
        runCatching { notifications.notify(ALL_TAG, ALL, summary) }
    }

    private fun person(key: String, name: String, icon: IconCompat?): Person =
        Person.Builder().setKey(key).setName(name).setIcon(icon).build()

    private fun opens(context: Context, route: String): Intent =
        Intent(Intent.ACTION_VIEW, Uri.parse("vinabike://app/open?route=${Uri.encode(route)}"))
            .setClass(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)

    private fun tap(context: Context, key: String, opens: Intent): PendingIntent = PendingIntent.getActivity(
        context,
        key.hashCode(),
        opens,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun active(context: Context): List<StatusBarNotification> =
        context.getSystemService(NotificationManager::class.java)?.activeNotifications.orEmpty().toList()

    private fun chats(context: Context): List<StatusBarNotification> = active(context).filter {
        it.notification.group == GROUP && it.notification.flags and Notification.FLAG_GROUP_SUMMARY == 0
    }

    private fun isOn(context: Context, chat: String): Boolean = active(context).any { it.tag == chat }

    private fun marks(context: Context) = context.getSharedPreferences(STORE, Context.MODE_PRIVATE)
}
