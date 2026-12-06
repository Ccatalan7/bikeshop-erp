package com.vinabike.erp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PorterDuff
import android.graphics.PorterDuffColorFilter
import android.graphics.RectF
import android.graphics.Typeface
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.text.format.DateFormat
import android.util.AtomicFile
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Lo que entró y lo que salió en la pantalla de inicio: el mes en curso arriba
 * y los últimos 12 meses en barras.
 *
 * Todo el contenido es un dibujo, con la letra de la app (Barlow), porque la
 * pantalla de inicio no aplica una letra propia a los textos de un widget: se
 * dibuja una vez en claro y otra en oscuro, y la pantalla elige al cambiar de
 * tema. Lo que lee TalkBack va en la descripción del dibujo.
 *
 * La app arma todo lo que se muestra —montos, palabras y meses— en
 * `lib/modules/accounting/home_widget/finance_home_widget.dart` y lo pasa por
 * el canal `com.vinabike.erp/home_widget` cada vez que tiene datos frescos.
 * Acá sólo se guarda y se dibuja: con la app cerrada se ve lo último que llegó,
 * con la hora en que se armó.
 */
class FinanceWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val snapshot = FinanceSnapshot.read(context)
        ids.forEach { draw(context, manager, it, snapshot) }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        draw(context, manager, id, FinanceSnapshot.read(context))
    }

    companion object {
        /** Guarda lo que manda la app (null lo borra: sesión cerrada o sin acceso) y redibuja. */
        fun show(context: Context, snapshot: String?) {
            val file = snapshotFile(context)
            if (snapshot == null) {
                file.delete()
            } else {
                keep(file, snapshot)
            }
            redraw(context)
        }

        fun redraw(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, FinanceWidget::class.java))
            if (ids.isEmpty()) return
            val snapshot = FinanceSnapshot.read(context)
            ids.forEach { draw(context, manager, it, snapshot) }
        }

        /** Si la pantalla de inicio acepta que la app le ofrezca el widget. */
        fun canPin(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            return AppWidgetManager.getInstance(context).isRequestPinAppWidgetSupported
        }

        /** Le pide a la pantalla de inicio agregar el widget; ella lo confirma con la persona. */
        fun pin(context: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            val manager = AppWidgetManager.getInstance(context)
            if (!manager.isRequestPinAppWidgetSupported) return false
            return manager.requestPinAppWidget(
                ComponentName(context, FinanceWidget::class.java),
                null,
                null,
            )
        }
    }
}

private const val SNAPSHOT_FILE = "finance_widget.json"

/** Bajo este alto, el widget va en una fila: el mes a la izquierda y las barras al lado. */
private const val ONE_ROW_BELOW_DP = 160

/** Desde este alto aparece la fila de los 12 meses. */
private const val YEAR_ROW_FROM_DP = 270

/** Fuera del respaldo de Android: son las finanzas del taller. */
private fun snapshotFile(context: Context) =
    AtomicFile(File(context.noBackupFilesDir, SNAPSHOT_FILE))

private fun keep(file: AtomicFile, text: String) {
    val out = file.startWrite()
    try {
        out.write(text.toByteArray(Charsets.UTF_8))
        file.finishWrite(out)
    } catch (error: Exception) {
        file.failWrite(out)
        throw error
    }
}

/** Lo que la app mandó, ya leído. Las claves las fija `financeWidgetSnapshot` en Dart. */
internal class FinanceSnapshot(
    val builtAt: OffsetDateTime?,
    val label: String,
    val netText: String,
    val sub: String,
    val yearLabel: String,
    val year: List<Figure>,
    val described: String,
    val keyIn: String,
    val keyOut: String,
    val yesterday: String,
    val monthShort: List<String>,
    val months: List<Month>,
) {
    class Month(val initial: String, val income: Double, val expense: Double)

    /** Una cifra de la fila de los 12 meses: el monto y su palabra («$31,5 M», «Entró»). */
    class Figure(val value: String, val label: String)

    companion object {
        fun read(context: Context): FinanceSnapshot? = try {
            val file = snapshotFile(context)
            if (!file.baseFile.exists()) null else parse(String(file.readFully(), Charsets.UTF_8))
        } catch (_: Exception) {
            null
        }

        fun parse(text: String): FinanceSnapshot? {
            val json = JSONObject(text)
            if (json.optInt("v") != 2) return null
            val words = json.optJSONObject("words") ?: JSONObject()
            val rows = json.optJSONArray("months") ?: return null
            val months = (0 until rows.length()).mapNotNull { index ->
                rows.optJSONObject(index)?.let {
                    Month(
                        initial = it.optString("s"),
                        income = it.optDouble("i", 0.0),
                        expense = it.optDouble("e", 0.0),
                    )
                }
            }
            val figures = json.optJSONArray("year")
            val year = if (figures == null) {
                emptyList()
            } else {
                (0 until figures.length()).mapNotNull { index ->
                    figures.optJSONObject(index)?.let { Figure(it.optString("v"), it.optString("l")) }
                }
            }
            val short = words.optJSONArray("month_short")
            return FinanceSnapshot(
                builtAt = json.optString("at").takeIf { it.isNotBlank() }?.let {
                    try {
                        OffsetDateTime.parse(it)
                    } catch (_: Exception) {
                        null
                    }
                },
                label = json.optString("label"),
                netText = json.optString("net_text"),
                sub = json.optString("sub"),
                yearLabel = json.optString("year_label"),
                year = year,
                described = json.optString("described"),
                keyIn = words.optString("in"),
                keyOut = words.optString("out"),
                yesterday = words.optString("yesterday"),
                monthShort = if (short == null) emptyList() else (0 until short.length()).map { short.optString(it) },
                months = months,
            )
        }
    }

    /** «17:10», «ayer 17:10» o «4 dic», en la hora y el formato del teléfono. */
    fun updatedText(context: Context, zone: ZoneId = ZoneId.systemDefault()): String {
        val at = builtAt?.atZoneSameInstant(zone) ?: return ""
        val today = LocalDate.now(zone)
        val pattern = if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm a"
        val time = at.format(DateTimeFormatter.ofPattern(pattern))
        val day = at.toLocalDate()
        return when (day) {
            today -> time
            today.minusDays(1) -> "$yesterday $time"
            else -> "${day.dayOfMonth} ${monthShort.getOrNull(day.monthValue - 1) ?: day.monthValue}"
        }
    }
}

private fun draw(
    context: Context,
    manager: AppWidgetManager,
    id: Int,
    snapshot: FinanceSnapshot?,
) {
    val (widthDp, heightDp) = sizeDp(context, manager, id)
    val density = context.resources.displayMetrics.density
    val oneRow = heightDp < ONE_ROW_BELOW_DP
    // El borde: 18 dp; en una fila, 16 a los lados y 14 arriba y abajo.
    val side = ((if (oneRow) 16 else 18) * density).roundToInt()
    val edge = ((if (oneRow) 14 else 18) * density).roundToInt()
    val width = max(1, (widthDp * density).roundToInt() - 2 * side)
    val height = max(1, (heightDp * density).roundToInt() - 2 * edge)

    val views = RemoteViews(context.packageName, R.layout.finance_widget)
    views.setOnClickPendingIntent(R.id.finance_widget_root, opensDashboard(context))
    views.setViewPadding(R.id.finance_widget_root, side, edge, side, edge)
    views.setContentDescription(
        R.id.finance_widget_canvas,
        snapshot?.described?.takeIf { it.isNotBlank() } ?: context.getString(R.string.finance_widget_empty),
    )

    val face = Face.of(context)
    fun picture(night: Boolean): Bitmap {
        val pen = Pen(context, face, palette(context, night))
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        when {
            snapshot == null || snapshot.months.isEmpty() -> pen.empty(canvas, width, height, oneRow)
            oneRow -> pen.oneRow(canvas, width, height, snapshot)
            else -> pen.card(canvas, width, height, heightDp, snapshot)
        }
        return bitmap
    }

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        // Una versión para cada tema: la pantalla de inicio elige sola al
        // cambiar entre claro y oscuro, sin esperar a que la app redibuje.
        views.setIcon(
            R.id.finance_widget_canvas,
            "setImageIcon",
            Icon.createWithBitmap(picture(night = false)),
            Icon.createWithBitmap(picture(night = true)),
        )
    } else {
        val night = (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
            Configuration.UI_MODE_NIGHT_YES
        views.setImageViewBitmap(R.id.finance_widget_canvas, picture(night))
    }
    manager.updateAppWidget(id, views)
}

/** Tocar el widget abre el Inicio, por el mismo enlace que ya entiende la app. */
private fun opensDashboard(context: Context): PendingIntent {
    val intent = Intent(Intent.ACTION_VIEW, Uri.parse("vinabike://app/open?route=%2Fdashboard"))
        .setClass(context, MainActivity::class.java)
        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
    return PendingIntent.getActivity(
        context,
        0,
        intent,
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )
}

/** Ancho y alto del widget en dp: en vertical, el ancho mínimo y el alto máximo. */
private fun sizeDp(context: Context, manager: AppWidgetManager, id: Int): Pair<Int, Int> {
    val options = manager.getAppWidgetOptions(id)
    val portrait = context.resources.configuration.orientation != Configuration.ORIENTATION_LANDSCAPE
    val width = options.getInt(
        if (portrait) AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH else AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH,
    )
    val height = options.getInt(
        if (portrait) AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT else AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT,
    )
    return (if (width > 0) width else 250) to (if (height > 0) height else 180)
}

/**
 * Barlow, la letra de la app, y la marca «VB» con la llave: se leen de los
 * mismos archivos que usa Flutter (pubspec.yaml, `assets/fonts/` y
 * `assets/images/loading_logo.png`), así no hay copias aparte para el widget.
 */
private class Face(context: Context) {
    val medium: Typeface = load(context, "Barlow-Medium.ttf", Typeface.NORMAL)
    val semibold: Typeface = load(context, "Barlow-SemiBold.ttf", Typeface.BOLD)
    val bold: Typeface = load(context, "Barlow-Bold.ttf", Typeface.BOLD)

    /** La marca recortada a su contorno (el archivo trae aire alrededor), o null si no se pudo leer. */
    val mark: Bitmap? = loadMark(context)

    companion object {
        @Volatile
        private var loaded: Face? = null

        fun of(context: Context): Face =
            loaded ?: synchronized(this) { loaded ?: Face(context.applicationContext).also { loaded = it } }

        private fun load(context: Context, file: String, fallback: Int): Typeface = try {
            Typeface.createFromAsset(context.assets, "flutter_assets/assets/fonts/$file")
        } catch (_: Exception) {
            Typeface.defaultFromStyle(fallback)
        }

        private fun loadMark(context: Context): Bitmap? = try {
            context.assets.open("flutter_assets/assets/images/loading_logo.png").use { stream ->
                val full = BitmapFactory.decodeStream(stream) ?: return null
                var left = full.width
                var top = full.height
                var right = -1
                var bottom = -1
                val row = IntArray(full.width)
                for (y in 0 until full.height) {
                    full.getPixels(row, 0, full.width, 0, y, full.width, 1)
                    for (x in row.indices) {
                        if ((row[x] ushr 24) > 16) {
                            if (x < left) left = x
                            if (x > right) right = x
                            if (y < top) top = y
                            if (y > bottom) bottom = y
                        }
                    }
                }
                if (right < left || bottom < top) null
                else Bitmap.createBitmap(full, left, top, right - left + 1, bottom - top + 1)
            }
        } catch (_: Exception) {
            null
        }
    }
}

/** Los colores del widget, leídos de values/ o values-night/. */
private class Palette(
    val ink: Int,
    val ink2: Int,
    val ink3: Int,
    val income: Int,
    val expense: Int,
    val track: Int,
    val trackNow: Int,
    val rule: Int,
)

private fun palette(context: Context, night: Boolean): Palette {
    val config = Configuration(context.resources.configuration).apply {
        uiMode = (uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
            (if (night) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO)
    }
    val themed = context.createConfigurationContext(config)
    return Palette(
        ink = themed.getColor(R.color.finance_widget_ink),
        ink2 = themed.getColor(R.color.finance_widget_ink_2),
        ink3 = themed.getColor(R.color.finance_widget_ink_3),
        income = themed.getColor(R.color.finance_widget_in),
        expense = themed.getColor(R.color.finance_widget_out),
        track = themed.getColor(R.color.finance_widget_track),
        trackNow = themed.getColor(R.color.finance_widget_track_now),
        rule = themed.getColor(R.color.finance_widget_rule),
    )
}

/**
 * Dibuja el widget en dp fijos, como el lienzo «Widget Vinabike»: una fila
 * con el mes, la hora y la marca en la esquina, la cifra grande, el detalle
 * del mes con la leyenda, las barras, y la fila de los 12 meses cuando hay alto.
 */
private class Pen(context: Context, private val face: Face, private val palette: Palette) {
    private val density = context.resources.displayMetrics.density
    private val spanish = Locale("es", "CL")
    private val updated = { snapshot: FinanceSnapshot -> snapshot.updatedText(context) }
    private val emptyText = context.getString(R.string.finance_widget_empty)
    private val emptyLabel = context.getString(R.string.finance_widget_label)

    private fun dp(value: Float) = value * density

    private fun paint(
        typeface: Typeface,
        size: Float,
        color: Int,
        spacing: Float = 0f,
        align: Paint.Align = Paint.Align.LEFT,
    ) = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        this.typeface = typeface
        textSize = dp(size)
        this.color = color
        letterSpacing = spacing
        textAlign = align
        fontFeatureSettings = "tnum"
    }

    private fun label() = paint(face.semibold, 11.5f, palette.ink3, spacing = 0.11f)

    /**
     * La marca «VB» de un solo color, apoyada en la esquina de arriba a la
     * derecha; devuelve el ancho que ocupó (0 si no hay marca). Se achica por
     * mitades antes del tamaño final para que la llave no salga dentada.
     */
    private fun Canvas.mark(right: Float, top: Float, height: Float): Float {
        val source = face.mark ?: return 0f
        val tall = max(1, height.roundToInt())
        val wide = max(1, (height * source.width / source.height).roundToInt())
        var step = source
        while (step.width / 2 >= wide && step.height / 2 >= tall) {
            step = Bitmap.createScaledBitmap(step, step.width / 2, step.height / 2, true)
        }
        val fitted = Bitmap.createScaledBitmap(step, wide, tall, true)
        val tint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
            colorFilter = PorterDuffColorFilter(palette.ink3, PorterDuff.Mode.SRC_IN)
        }
        drawBitmap(fitted, right - wide, top, tint)
        return wide.toFloat()
    }

    /** Una línea de texto centrada en una franja de alto [box]; se corta con «…» si no cabe en [room]. */
    private fun Canvas.line(text: String, paint: TextPaint, x: Float, top: Float, box: Float, room: Float) {
        val metrics = paint.fontMetrics
        val baseline = top + (box - (metrics.descent - metrics.ascent)) / 2 - metrics.ascent
        val fits = TextUtils.ellipsize(text, paint, max(0f, room), TextUtils.TruncateAt.END).toString()
        drawText(fits, x, baseline, paint)
    }

    fun card(canvas: Canvas, width: Int, height: Int, heightDp: Int, snapshot: FinanceSnapshot) {
        val w = width.toFloat()
        // Arriba: el mes y la hora en que se armó a la izquierda; la marca en la esquina.
        val markWidth = canvas.mark(w, dp(0.5f), dp(15f))
        val room = if (markWidth > 0) w - markWidth - dp(12f) else w
        val month = snapshot.label.uppercase(spanish)
        val monthPaint = label()
        canvas.line(month, monthPaint, 0f, 0f, dp(16f), room)
        val stamp = updated(snapshot)
        if (stamp.isNotEmpty()) {
            val x = monthPaint.measureText(month) + dp(6f)
            canvas.line("· $stamp", paint(face.medium, 11.5f, palette.ink3), x, 0f, dp(16f), room - x)
        }

        val hero = paint(face.semibold, 36f, palette.ink, spacing = -0.017f)
        canvas.line(snapshot.netText, hero, 0f, dp(16f), dp(40f), w)

        val sub = paint(face.medium, 13f, palette.ink2)
        val keyText = paint(face.medium, 11f, palette.ink3)
        val keys = listOf(snapshot.keyIn to palette.income, snapshot.keyOut to palette.expense)
        val keysWidth = keys.sumOf { (word, _) -> (dp(8f) + dp(5f) + keyText.measureText(word)).toDouble() }.toFloat() +
            dp(10f) * (keys.size - 1)
        val subWidth = sub.measureText(snapshot.sub)
        val showKeys = subWidth + dp(12f) + keysWidth <= w
        canvas.line(snapshot.sub, sub, 0f, dp(56f), dp(20f), if (showKeys) w - keysWidth - dp(12f) else w)
        if (showKeys) {
            var x = w - keysWidth
            val swatch = Paint(Paint.ANTI_ALIAS_FLAG)
            keys.forEach { (word, color) ->
                swatch.color = color
                val top = dp(56f) + (dp(20f) - dp(8f)) / 2
                canvas.drawRoundRect(RectF(x, top, x + dp(8f), top + dp(8f)), dp(2.5f), dp(2.5f), swatch)
                x += dp(13f)
                canvas.line(word, keyText, x, dp(56f), dp(20f), w - x)
                x += keyText.measureText(word) + dp(10f)
            }
        }

        val yearRow = heightDp >= YEAR_ROW_FROM_DP && snapshot.year.size == 3
        val bottom = if (yearRow) height - dp(60f) else height.toFloat()
        bars(canvas, RectF(0f, dp(86f), w, bottom), snapshot.months)
        if (yearRow) year(canvas, w, bottom, snapshot)
    }

    /** La fila de los 12 meses: la palabra a la izquierda y tres cifras a la derecha. */
    private fun year(canvas: Canvas, w: Float, top: Float, snapshot: FinanceSnapshot) {
        val rule = Paint().apply { color = palette.rule }
        canvas.drawRect(0f, top + dp(12f), w, top + dp(12f) + max(1f, dp(1f)), rule)
        val row = top + dp(25f)
        val value = paint(face.semibold, 17f, palette.ink, align = Paint.Align.RIGHT)
        val word = paint(face.medium, 11.5f, palette.ink3, align = Paint.Align.RIGHT)
        var right = w
        snapshot.year.asReversed().forEach { figure ->
            val column = max(value.measureText(figure.value), word.measureText(figure.label))
            canvas.line(figure.value, value, right, row, dp(20f), column)
            canvas.line(figure.label, word, right, row + dp(21f), dp(14f), column)
            right -= column + dp(18f)
        }
        // «Últimos 12 meses» en dos líneas, apoyadas en la base de la fila.
        val small = paint(face.semibold, 10.5f, palette.ink3, spacing = 0.11f)
        val words = snapshot.yearLabel.uppercase(spanish)
        val cut = words.indexOf(' ')
        val lines = if (cut > 0) listOf(words.substring(0, cut), words.substring(cut + 1)) else listOf(words)
        val room = right
        lines.forEachIndexed { index, text ->
            canvas.line(text, small, 0f, row + dp(35f) - dp(13f) * (lines.size - index), dp(13f), room)
        }
    }

    fun oneRow(canvas: Canvas, width: Int, height: Int, snapshot: FinanceSnapshot) {
        val w = width.toFloat()
        val gutter = dp(14f)
        val chartWidth = (w - gutter) * 0.45f
        val withChart = chartWidth >= dp(60f)
        val column = if (withChart) w - gutter - chartWidth else w
        val top = (height - dp(72f)) / 2
        val markWidth = canvas.mark(w, 0f, dp(13f))
        val labelRoom = if (withChart || markWidth == 0f) column else column - markWidth - dp(8f)
        canvas.line(snapshot.label.uppercase(spanish), label(), 0f, top, dp(16f), labelRoom)
        canvas.line(snapshot.netText, paint(face.semibold, 30f, palette.ink, spacing = -0.017f), 0f, top + dp(18f), dp(34f), column)
        canvas.line(snapshot.sub, paint(face.medium, 12.5f, palette.ink2), 0f, top + dp(54f), dp(18f), column)
        // Las barras parten bajo la marca, que ocupa la esquina.
        val chartTop = if (markWidth > 0) dp(19f) else 0f
        if (withChart) bars(canvas, RectF(w - chartWidth, chartTop, w, height.toFloat()), snapshot.months)
    }

    fun empty(canvas: Canvas, width: Int, height: Int, oneRow: Boolean) {
        val markWidth = canvas.mark(width.toFloat(), dp(0.5f), dp(if (oneRow) 13f else 15f))
        val room = if (markWidth > 0) width - markWidth - dp(12f) else width.toFloat()
        canvas.line(emptyLabel.uppercase(spanish), label(), 0f, 0f, dp(16f), room)
        val text = paint(face.medium, if (oneRow) 13f else 15f, palette.ink2)
        val layout = StaticLayout.Builder.obtain(emptyText, 0, emptyText.length, text, width)
            .setAlignment(Layout.Alignment.ALIGN_NORMAL)
            .setMaxLines(if (oneRow) 2 else 3)
            .setEllipsize(TextUtils.TruncateAt.END)
            .build()
        canvas.save()
        canvas.translate(0f, dp(if (oneRow) 20f else 26f))
        layout.draw(canvas)
        canvas.restore()
    }

    /**
     * Los meses en barras: lo que entró y lo que salió lado a lado, con la
     * punta redonda, sobre un riel por mes (el del mes en curso, más marcado)
     * y la inicial del mes abajo. Si el gráfico queda angosto se quitan los
     * rieles, y si no caben las iniciales, también.
     */
    private fun bars(canvas: Canvas, area: RectF, months: List<FinanceSnapshot.Month>) {
        val count = max(1, months.size)
        val slot = area.width() / count
        val initial = paint(face.medium, 11f, palette.ink3, align = Paint.Align.CENTER)
        val current = paint(face.bold, 11f, palette.ink, align = Paint.Align.CENTER)
        val initials = slot >= initial.measureText("M") + dp(3f)
        val metrics = initial.fontMetrics
        val band = if (initials) (metrics.descent - metrics.ascent) + dp(6f) else 0f

        val top = area.top + dp(2f)
        val base = area.bottom - band
        val plot = max(1f, base - top)
        val bar = min(slot * 0.27f, dp(7.5f))
        val gap = max(dp(1.2f), bar * 0.27f)
        val pair = 2 * bar + gap
        val rails = slot >= dp(20f)

        val fill = Paint(Paint.ANTI_ALIAS_FLAG)
        if (!rails) {
            fill.color = palette.rule
            canvas.drawRect(area.left, base, area.right, base + max(1f, dp(1f)), fill)
        }
        val peak = months.maxOfOrNull { max(it.income, it.expense) } ?: 0.0
        fun tall(value: Double): Float {
            if (peak <= 0.0 || value <= 0.0) return 0f
            return max((value / peak).toFloat() * plot, dp(2f))
        }
        months.forEachIndexed { index, month ->
            val center = area.left + slot * index + slot / 2
            val left = center - pair / 2
            if (rails) {
                val railWidth = pair + dp(8f)
                val radius = min(railWidth / 2, dp(9f))
                fill.color = if (index == months.lastIndex) palette.trackNow else palette.track
                canvas.drawRoundRect(RectF(center - railWidth / 2, top, center + railWidth / 2, base), radius, radius, fill)
            }
            fill.color = palette.income
            roundedTop(canvas, left, base, bar, tall(month.income), fill)
            fill.color = palette.expense
            roundedTop(canvas, left + bar + gap, base, bar, tall(month.expense), fill)
            if (initials) {
                canvas.drawText(
                    month.initial,
                    center,
                    area.bottom - metrics.descent - dp(1f),
                    if (index == months.lastIndex) current else initial,
                )
            }
        }
    }
}

/** Una barra parada en la línea de base, con la punta redonda. */
private fun roundedTop(canvas: Canvas, left: Float, base: Float, width: Float, height: Float, paint: Paint) {
    if (height <= 0f) return
    val radius = min(width / 2, height)
    val path = Path().apply {
        addRoundRect(
            RectF(left, base - height, left + width, base),
            floatArrayOf(radius, radius, radius, radius, 0f, 0f, 0f, 0f),
            Path.Direction.CW,
        )
    }
    canvas.drawPath(path, paint)
}
