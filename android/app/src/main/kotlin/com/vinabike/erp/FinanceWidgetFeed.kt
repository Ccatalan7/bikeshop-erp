package com.vinabike.erp

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.SystemClock
import android.util.AtomicFile
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * De dónde saca sus cifras el widget «Ingresos y gastos»: se las pide directo al
 * servidor, con la app cerrada o abierta (dueño, 2026-12-23: «siempre tengo que
 * manualmente estar entrando a la aplicación»).
 *
 * La app, con la sesión de la persona, deja acá una llave de este teléfono que sólo
 * sirve para leer esto (`finance_widget_link_v1`). La sesión no se toca: renovarla
 * desde aquí cerraría la de la app.
 *
 * Mira en cuatro momentos: cuando el servidor avisa que entró o salió plata
 * ([FinanceWidgetPing]), apenas se prende la pantalla y cada minuto con ella prendida
 * (lo pone `FinanceWidget`), y cuando la app se abre. Con la pantalla apagada, nunca.
 *
 * Pregunta con la marca de lo que ya muestra: si no se movió plata, la respuesta es
 * la hora y nada más (`20261231370000`), así que mirar seguido casi no cuesta.
 */
internal object FinanceWidgetFeed {
    private const val LINK_FILE = "finance_widget_link.json"

    /** Un aviso de Google da unos 10 segundos en total. */
    private const val WAIT_MS = 4_500

    /**
     * Al prender la pantalla la conexión tarda un momento en volver, y mientras tanto
     * falla al tiro. Si falló antes de [QUICK_MS] se intenta una vez más.
     */
    private const val QUICK_MS = 1_500L
    private const val RETRY_MS = 2_000L

    private val reader = Executors.newSingleThreadExecutor()

    /** Hay una lectura por partir: otro aviso igual no agrega nada. */
    private val waiting = AtomicBoolean(false)

    private class Link(val user: String, val url: String, val apiKey: String, val key: String)

    private sealed class Answer {
        class Figures(val text: String) : Answer()

        /** No se movió plata desde lo que se muestra: sólo la hora en que se miró. */
        class Same(val at: String) : Answer()

        /** La llave ya no sirve: se cerró la sesión o la persona no tiene acceso. */
        object Over : Answer()

        /** Sin conexión, o el servidor no contestó: queda lo último que se vio. */
        object Silence : Answer()
    }

    /** Con otra llave pública de la app hay que conectarlo de nuevo: la guardada puede no servir más. */
    fun isLinked(context: Context, user: String, apiKey: String): Boolean =
        link(context)?.let { it.user == user && it.apiKey == apiKey } ?: false

    fun connect(context: Context, user: String, url: String, apiKey: String, key: String) {
        val text = JSONObject().put("user", user).put("url", url).put("api_key", apiKey).put("key", key).toString()
        file(context).let { file ->
            val out = file.startWrite()
            try {
                out.write(text.toByteArray(Charsets.UTF_8))
                file.finishWrite(out)
            } catch (error: Exception) {
                file.failWrite(out)
                throw error
            }
        }
        look(context)
    }

    /** Se cerró la sesión o la persona ya no ve la contabilidad: el widget queda vacío. */
    fun disconnect(context: Context) {
        val link = link(context)
        file(context).delete()
        FinanceWidget.show(context, null)
        if (link != null) reader.execute { post(link, "finance_widget_unlink_v1") }
    }

    /** Lee y redibuja, fuera del hilo de la pantalla. [done] se llama siempre. */
    fun look(context: Context, done: () -> Unit = {}) {
        val app = context.applicationContext
        // Sin un widget puesto no hay para quién mirar, y el servidor deja de avisar.
        if (!FinanceWidget.isPlaced(app) || waiting.getAndSet(true)) {
            done()
            return
        }
        reader.execute {
            waiting.set(false)
            try {
                val link = link(app)
                when (val answer = if (link == null) Answer.Silence else read(link, FinanceWidget.mark(app))) {
                    is Answer.Figures -> FinanceWidget.show(app, answer.text)
                    is Answer.Same -> FinanceWidget.seen(app, answer.at)
                    Answer.Over -> {
                        file(app).delete()
                        FinanceWidget.show(app, null)
                    }
                    // Redibuja igual: a medianoche «Hoy» ya no es el de ayer, y sin conexión lo dice.
                    Answer.Silence -> FinanceWidget.unanswered(app, linked = link != null)
                }
            } finally {
                done()
            }
        }
    }

    private fun read(link: Link, mark: String?): Answer {
        val started = SystemClock.elapsedRealtime()
        var answer = post(link, "finance_widget_read_v1", mark)
        if (answer == null && SystemClock.elapsedRealtime() - started < QUICK_MS) {
            Thread.sleep(RETRY_MS)
            answer = post(link, "finance_widget_read_v1", mark)
        }
        val (code, body) = answer ?: return Answer.Silence
        if (code != HttpURLConnection.HTTP_OK) return Answer.Silence
        if (body.trim() == "null") return Answer.Over
        val json = try {
            JSONObject(body)
        } catch (_: Exception) {
            return Answer.Silence
        }
        return when {
            json.optBoolean("same") -> Answer.Same(json.optString("at"))
            FinanceSnapshot.parse(body) == null -> Answer.Silence
            else -> Answer.Figures(body)
        }
    }

    private fun post(link: Link, function: String, mark: String? = null): Pair<Int, String>? = try {
        val connection = URL("${link.url}/rest/v1/rpc/$function").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = WAIT_MS
            connection.readTimeout = WAIT_MS
            connection.doOutput = true
            connection.setRequestProperty("apikey", link.apiKey)
            connection.setRequestProperty("Content-Type", "application/json")
            val question = JSONObject().put("p_key", link.key)
            if (mark != null) question.put("p_mark", mark)
            connection.outputStream.use { it.write(question.toString().toByteArray(Charsets.UTF_8)) }
            val code = connection.responseCode
            val body = if (code == HttpURLConnection.HTTP_OK) {
                connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            } else {
                ""
            }
            code to body
        } finally {
            connection.disconnect()
        }
    } catch (_: Exception) {
        null
    }

    private fun link(context: Context): Link? = try {
        val file = file(context)
        if (!file.baseFile.exists()) {
            null
        } else {
            val json = JSONObject(String(file.readFully(), Charsets.UTF_8))
            Link(json.getString("user"), json.getString("url"), json.getString("api_key"), json.getString("key"))
        }
    } catch (_: Exception) {
        null
    }

    /** Fuera del respaldo de Android: la llave es de este teléfono. */
    private fun file(context: Context) = AtomicFile(File(context.noBackupFilesDir, LINK_FILE))
}

/**
 * El servidor avisa que entró o salió plata (`finance_widget_money_moved_internal_v1`).
 * El aviso no trae cifras ni muestra nada: sólo hace que el widget mire de nuevo.
 */
class FinanceWidgetPing : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.getStringExtra("kind") != "finance_widget") return
        val broadcast = goAsync()
        FinanceWidgetFeed.look(context) { broadcast.finish() }
    }
}
