package com.vinabike.erp

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Typeface
import androidx.core.content.ContextCompat
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min

/**
 * La cara de un chat en su aviso: el logo del proveedor si lo tiene cargado, o sus iniciales con un
 * tono que es siempre el mismo. WhatsApp e Instagram no entregan la foto de quien escribe.
 */
internal object ChatFace {
    /** Un ícono de Android: 108 de lado, y se ven los 72 del medio. */
    private const val SIDE = 324
    private const val SEEN = SIDE * 72 / 108
    private const val EDGE = (SIDE - SEEN) / 2

    private const val FOLDER = "chat_faces"
    private const val WAIT_MS = 4_000
    private const val MOST_BYTES = 3 * 1024 * 1024

    private val tones = listOf(R.color.chat_face_1, R.color.chat_face_2, R.color.chat_face_3, R.color.chat_face_4)

    private val reader = Executors.newSingleThreadExecutor()

    /** [isMarked]: Android le pone encima la marca de la app, abajo a la derecha, y las iniciales la esquivan. */
    fun of(context: Context, tone: String, name: String, picture: Bitmap?, isMarked: Boolean = false): Bitmap {
        val face = Bitmap.createBitmap(SIDE, SIDE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(face)
        if (picture != null) {
            canvas.drawColor(Color.WHITE)
            canvas.drawBitmap(picture, null, placeFor(picture), Paint(Paint.FILTER_BITMAP_FLAG))
            return face
        }
        // La misma cuenta que `PersonFace`: el tono de un compañero es el que tiene en la app.
        val turn = tone.fold(0L) { sum, unit -> (sum * 31 + unit.code) and 0x7fffffffL } % tones.size
        canvas.drawColor(ContextCompat.getColor(context, tones[turn.toInt()]))
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.WHITE }
        val initials = initials(name)
        if (initials.isEmpty()) {
            drawSomeone(canvas, paint)
        } else {
            paint.typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
            paint.textAlign = Paint.Align.CENTER
            paint.textSize = SEEN * .36f
            val middle = SIDE / 2f - if (isMarked) SEEN * .05f else 0f
            canvas.drawText(initials, SIDE / 2f, middle - (paint.ascent() + paint.descent()) / 2, paint)
        }
        return face
    }

    /** Lo que se ve de un ícono, para donde Android no le hace el recorte. */
    fun cut(face: Bitmap): Bitmap = Bitmap.createBitmap(face, EDGE, EDGE, SEEN, SEEN)

    /** «Juan Pérez» es JP; «Repuestos Sur · Dora», RS. Un número no tiene iniciales. */
    internal fun initials(name: String): String {
        val words = name.substringBefore(" · ").split(Regex("\\s+")).mapNotNull { word ->
            word.dropWhile { !it.isLetter() }.ifEmpty { null }
        }
        return when (words.size) {
            0 -> ""
            1 -> words[0].take(2)
            else -> "${words.first().first()}${words.last().first()}"
        }.uppercase()
    }

    private fun drawSomeone(canvas: Canvas, paint: Paint) {
        val middle = SIDE / 2f
        canvas.drawCircle(middle, middle - SEEN * .11f, SEEN * .14f, paint)
        canvas.drawRoundRect(
            RectF(middle - SEEN * .24f, middle + SEEN * .08f, middle + SEEN * .24f, middle + SEEN * .5f),
            SEEN * .2f,
            SEEN * .2f,
            paint,
        )
    }

    /** Una marca casi cuadrada llena la cara; una muy ancha se ve entera (`counterparty_avatar_image.dart`). */
    private fun placeFor(picture: Bitmap): RectF {
        val shape = picture.width.toFloat() / picture.height
        val fills = shape in .8f..1.25f
        val room = if (fills) SEEN.toFloat() else SEEN * .72f
        val scale = if (fills) {
            max(room / picture.width, room / picture.height)
        } else {
            min(room / picture.width, room / picture.height)
        }
        val wide = picture.width * scale / 2
        val tall = picture.height * scale / 2
        return RectF(SIDE / 2f - wide, SIDE / 2f - tall, SIDE / 2f + wide, SIDE / 2f + tall)
    }

    /** La imagen de [address], si ya se bajó. */
    fun kept(context: Context, address: String?): Bitmap? =
        address?.let { file(context, it) }?.takeIf { it.isFile }?.let { read(it) }

    /** Baja la imagen de [address] si falta. [then] corre siempre, y dice si llegó una. */
    fun fetch(context: Context, address: String?, then: (Boolean) -> Unit) {
        if (address == null) return then(false)
        val file = file(context, address)
        if (file.isFile) return then(false)
        reader.execute { then(file.isFile || download(address, file)) }
    }

    fun forget(context: Context) {
        folder(context).listFiles()?.forEach { it.delete() }
    }

    private fun read(file: File): Bitmap? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.path, size)
        var step = 1
        while (min(size.outWidth, size.outHeight) / (step * 2) >= SEEN) step *= 2
        return BitmapFactory.decodeFile(file.path, BitmapFactory.Options().apply { inSampleSize = step })
    }

    private fun download(address: String, file: File): Boolean = try {
        val connection = URL(address).openConnection() as HttpURLConnection
        try {
            connection.connectTimeout = WAIT_MS
            connection.readTimeout = WAIT_MS
            val part = File(file.path + ".part")
            val whole = connection.inputStream.use { from ->
                part.outputStream().use { to ->
                    val piece = ByteArray(16 * 1024)
                    var size = 0
                    var read = from.read(piece)
                    while (read >= 0 && size <= MOST_BYTES) {
                        to.write(piece, 0, read)
                        size += read
                        read = from.read(piece)
                    }
                    read < 0
                }
            }
            // Una que no es imagen no se guarda: quedan las iniciales.
            val works = whole && read(part) != null && part.renameTo(file)
            if (!works) part.delete()
            works
        } finally {
            connection.disconnect()
        }
    } catch (_: Exception) {
        false
    }

    private fun folder(context: Context) = File(context.cacheDir, FOLDER).apply { mkdirs() }

    private fun file(context: Context, address: String): File {
        val name = MessageDigest.getInstance("SHA-256").digest(address.toByteArray()).joinToString("") { "%02x".format(it) }
        return File(folder(context), name)
    }
}
