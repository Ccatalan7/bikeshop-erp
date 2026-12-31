package com.vinabike.erp

import android.content.Context
import android.util.AtomicFile
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL

/**
 * Preguntarle algo al servidor sin abrir la app: el widget de la pantalla de inicio y los
 * botones de un aviso. Nunca con la sesión de la persona: renovarla desde aquí cerraría la de
 * la app. Cada pregunta lleva su propia clave, que sirve sólo para eso.
 */
internal object ErpServer {
    private const val FILE = "erp_server.json"
    private const val BASE = "rest/v1/rpc/"

    /** Un aviso de Google, o un botón de una notificación, da unos 10 segundos en total. */
    private const val WAIT_MS = 4_500

    /** La app dice con qué servidor trabaja cada vez que se abre. */
    fun remember(context: Context, url: String, apiKey: String) {
        val text = JSONObject().put("url", url).put("api_key", apiKey).toString()
        val file = file(context)
        val out = file.startWrite()
        try {
            out.write(text.toByteArray(Charsets.UTF_8))
            file.finishWrite(out)
        } catch (error: Exception) {
            file.failWrite(out)
            throw error
        }
    }

    /** Llama a [function], de la base. Nulo si no hubo conexión, o si la app no se ha abierto nunca. */
    fun ask(context: Context, function: String, question: JSONObject): Pair<Int, String>? =
        post(context, "$BASE$function", question)

    /** Lo mismo a cualquier [path] del servidor: las funciones que no son de la base. */
    fun post(context: Context, path: String, question: JSONObject): Pair<Int, String>? {
        val server = try {
            JSONObject(String(file(context).readFully(), Charsets.UTF_8))
        } catch (_: Exception) {
            return null
        }
        return post(server.optString("url"), server.optString("api_key"), path, question)
    }

    fun ask(url: String, apiKey: String, function: String, question: JSONObject): Pair<Int, String>? =
        post(url, apiKey, "$BASE$function", question)

    private fun post(url: String, apiKey: String, path: String, question: JSONObject): Pair<Int, String>? = try {
        val connection = URL("$url/$path").openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = WAIT_MS
            connection.readTimeout = WAIT_MS
            connection.doOutput = true
            connection.setRequestProperty("apikey", apiKey)
            connection.setRequestProperty("Content-Type", "application/json")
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

    /** Fuera del respaldo de Android: es de este teléfono. */
    private fun file(context: Context) = AtomicFile(File(context.noBackupFilesDir, FILE))
}
