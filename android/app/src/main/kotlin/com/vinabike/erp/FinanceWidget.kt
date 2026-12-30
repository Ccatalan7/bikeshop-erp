package com.vinabike.erp

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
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
import android.os.PowerManager
import android.os.SystemClock
import android.text.Layout
import android.text.StaticLayout
import android.text.TextPaint
import android.text.TextUtils
import android.text.format.DateFormat
import android.util.AtomicFile
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject
import java.io.File
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.TemporalAdjusters
import java.util.Locale
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * Lo que entró en el mes en la pantalla de inicio, los últimos 12 meses en
 * barras y, en el pie, lo de hoy, la semana o los 12 meses: se elige tocando
 * el selector, y cada widget recuerda lo elegido (de partida, 12 meses).
 *
 * Todo el contenido es un dibujo, con la letra de la app (Barlow), porque la
 * pantalla de inicio no aplica una letra propia a los textos de un widget: se
 * dibuja una vez en claro y otra en oscuro, y la pantalla elige al cambiar de
 * tema. Lo que lee TalkBack va en la descripción del dibujo; las opciones del
 * selector son vistas transparentes encima del dibujo, con su propio nombre.
 *
 * Todo lo que se muestra —montos, palabras y meses— lo arma el servidor
 * (`finance_widget_snapshot_internal_v1`) y lo trae [FinanceWidgetFeed], sin pasar
 * por la app. Acá se guarda y se dibuja: sin conexión se ve lo último que llegó,
 * con su hora, y lo dice. Pasada la medianoche del taller mira de nuevo, para que
 * «Hoy» y «Semana» no muestren lo de un día o una semana anteriores.
 */
class FinanceWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val snapshot = FinanceSnapshot.read(context)
        ids.forEach { draw(context, manager, it, snapshot) }
        keepLooking(context, snapshot)
        // Recién puesto, o el teléfono recién encendido.
        look(context)
    }

    private fun look(context: Context) {
        val broadcast = goAsync()
        FinanceWidgetFeed.look(context) { broadcast.finish() }
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) {
        draw(context, manager, id, FinanceSnapshot.read(context))
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            ACTION_PERIOD -> {
                val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
                val period = intent.getStringExtra(EXTRA_PERIOD)
                if (id != AppWidgetManager.INVALID_APPWIDGET_ID && period != null) {
                    choices(context).edit().putString(choiceKey(id), period).apply()
                    draw(context, AppWidgetManager.getInstance(context), id, FinanceSnapshot.read(context))
                }
            }

            ACTION_MIDNIGHT -> look(context)
            // Con la pantalla apagada nadie lo ve: queda para cuando se prenda.
            ACTION_LOOK -> if (isScreenOn(context)) look(context) else keepLooking(context, FinanceSnapshot.read(context), first = 0)
            else -> super.onReceive(context, intent)
        }
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        val editor = choices(context).edit()
        ids.forEach { editor.remove(choiceKey(it)) }
        editor.apply()
    }

    override fun onDisabled(context: Context) {
        val alarms = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
        alarms.cancel(alarmIntent(context, ACTION_MIDNIGHT))
        alarms.cancel(alarmIntent(context, ACTION_LOOK))
    }

    companion object {
        /** Guarda lo que llegó del servidor (null lo borra: sesión cerrada o sin acceso) y redibuja. */
        fun show(context: Context, snapshot: String?) {
            val file = snapshotFile(context)
            if (snapshot == null) {
                file.delete()
            } else {
                keep(file, snapshot)
            }
            answered(context, true)
            redraw(context)
        }

        /** No se movió plata: las mismas cifras, con la hora de esta mirada. */
        fun seen(context: Context, at: String) {
            val file = snapshotFile(context)
            try {
                val json = JSONObject(String(file.readFully(), Charsets.UTF_8))
                if (!json.has(WHOLE)) json.put(WHOLE, json.optString("at"))
                keep(file, json.put("at", at).toString())
            } catch (_: Exception) {
                // Sin lo guardado no hay marca: la próxima mirada trae las cifras completas.
            }
            answered(context, true)
            redraw(context)
        }

        /** El servidor no contestó: queda lo último, y si el teléfono está conectado al widget lo dice. */
        fun unanswered(context: Context, linked: Boolean) {
            answered(context, !linked)
            redraw(context)
        }

        /**
         * La marca de lo que se muestra, para preguntar si cambió algo. Cada media hora va
         * sin ella y llegan las cifras completas, aunque la marca no haya visto un cambio.
         */
        fun mark(context: Context): String? = try {
            val json = JSONObject(String(snapshotFile(context).readFully(), Charsets.UTF_8))
            val whole = OffsetDateTime.parse(json.optString(WHOLE).ifBlank { json.optString("at") })
            json.optString("mark").takeIf { it.isNotBlank() && whole.isAfter(OffsetDateTime.now().minusMinutes(30)) }
        } catch (_: Exception) {
            null
        }

        fun redraw(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, FinanceWidget::class.java))
            if (ids.isEmpty()) return
            val snapshot = FinanceSnapshot.read(context)
            ids.forEach { draw(context, manager, it, snapshot) }
            keepLooking(context, snapshot)
        }

        fun isPlaced(context: Context): Boolean = AppWidgetManager.getInstance(context)
            .getAppWidgetIds(ComponentName(context, FinanceWidget::class.java)).isNotEmpty()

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

/** Cuándo llegaron las cifras completas, si después sólo se confirmó la hora. */
private const val WHOLE = "whole"

/** Bajo este alto, el widget va en una fila: el mes a la izquierda y las barras al lado. */
private const val ONE_ROW_BELOW_DP = 160

/** Desde este alto aparece el pie con su selector. */
private const val FOOTER_FROM_DP = 270

private const val ACTION_PERIOD = "com.vinabike.erp.FINANCE_WIDGET_PERIOD"
private const val ACTION_MIDNIGHT = "com.vinabike.erp.FINANCE_WIDGET_MIDNIGHT"
private const val ACTION_LOOK = "com.vinabike.erp.FINANCE_WIDGET_LOOK"
private const val EXTRA_PERIOD = "period"

/**
 * Las opciones del selector del pie, en orden, con la vista que se toca en
 * `finance_widget.xml`. Los nombres que se leen los manda el servidor.
 */
private val TABS = listOf(
    "today" to R.id.finance_widget_tab_today,
    "week" to R.id.finance_widget_tab_week,
    "year" to R.id.finance_widget_tab_year,
)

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

/** Lo elegido en el pie de cada widget (por su id). */
private fun choices(context: Context): SharedPreferences =
    context.getSharedPreferences("finance_widget", Context.MODE_PRIVATE)

private fun choiceKey(id: Int) = "period_$id"

/** Si el servidor contestó la última vez que se miró. */
private fun answered(context: Context, yes: Boolean) =
    choices(context).edit().putBoolean("answered", yes).apply()

private fun wasAnswered(context: Context): Boolean = choices(context).getBoolean("answered", true)

private fun isScreenOn(context: Context): Boolean =
    (context.getSystemService(Context.POWER_SERVICE) as? PowerManager)?.isInteractive ?: true

/**
 * Cada cuánto mira con la pantalla prendida, aunque ningún aviso haya llegado. Eran 10
 * minutos: a los 8 se veía la hora de antes, y si no hubo ventas parecía pegado (dueño,
 * 2026-12-30: «actualizado casi en vivo», «sin gastar muchos recursos ni batería»).
 */
private const val LOOK_EVERY_MS = 60 * 1_000L

private fun alarmIntent(context: Context, action: String): PendingIntent = PendingIntent.getBroadcast(
    context,
    0,
    Intent(context, FinanceWidget::class.java).setAction(action),
    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
)

/**
 * Las próximas dos miradas por su cuenta: en un minuto y pasada la medianoche del
 * taller. Ninguna despierta el teléfono. Con la pantalla apagada Android guarda las
 * que se vencen y las suelta todas al prenderla: por eso mira justo cuando alguien lo
 * va a ver. [first] es cuánto falta para la próxima; 0 la deja vencida.
 */
private fun keepLooking(context: Context, snapshot: FinanceSnapshot?, first: Long = LOOK_EVERY_MS) {
    val alarms = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
    alarms.setInexactRepeating(
        AlarmManager.ELAPSED_REALTIME,
        SystemClock.elapsedRealtime() + first,
        LOOK_EVERY_MS,
        alarmIntent(context, ACTION_LOOK),
    )
    val zone = snapshot?.zone ?: ZoneId.systemDefault()
    val at = LocalDate.now(zone).plusDays(1).atStartOfDay(zone).plusMinutes(1)
    alarms.set(AlarmManager.RTC, at.toInstant().toEpochMilli(), alarmIntent(context, ACTION_MIDNIGHT))
}

/** Lo que mandó el servidor, ya leído. Las claves las fija `finance_widget_snapshot_internal_v1`. */
internal class FinanceSnapshot(
    val builtAt: OffsetDateTime?,
    /** La del taller: su día es el que manda, esté donde esté el teléfono. */
    val zone: ZoneId,
    val day: LocalDate?,
    val week: LocalDate?,
    val label: String,
    val hero: String,
    val sub: String,
    val described: String,
    val period: String,
    val periods: List<Period>,
    val keyIn: String,
    val keyOut: String,
    val yesterday: String,
    val unknown: String,
    val stale: String,
    val chosen: String,
    val monthShort: List<String>,
    val months: List<Month>,
) {
    class Month(val initial: String, val income: Double, val expense: Double)

    /** Una opción del pie («Hoy», «Semana», «12 meses») con lo que entró, salió y quedó. */
    class Period(
        val key: String,
        val tab: String,
        val income: String,
        val incomeShort: String,
        val expense: String,
        val expenseShort: String,
        val net: String,
        val netShort: String,
        val netWord: String,
        val said: String,
    ) {
        /** La misma opción sin cifras, cuando lo guardado ya no es de hoy o de esta semana. */
        fun unknown(dash: String, stale: String) =
            Period(key, tab, dash, dash, dash, dash, dash, dash, netWord, "$tab: $stale.")
    }

    /**
     * La opción [key] (o la de partida, si no hay una elegida): «Hoy» y
     * «Semana» van sin cifras si lo guardado es de otro día o de otra semana.
     */
    fun period(key: String?, today: LocalDate = LocalDate.now(zone)): Period? {
        val option = periods.firstOrNull { it.key == key }
            ?: periods.firstOrNull { it.key == period }
            ?: periods.firstOrNull()
            ?: return null
        val old = when (option.key) {
            "today" -> day != today
            "week" -> week != today.with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
            else -> false
        }
        return if (old) option.unknown(unknown, stale) else option
    }

    companion object {
        fun read(context: Context): FinanceSnapshot? = try {
            val file = snapshotFile(context)
            if (!file.baseFile.exists()) null else parse(String(file.readFully(), Charsets.UTF_8))
        } catch (_: Exception) {
            null
        }

        fun parse(text: String): FinanceSnapshot? {
            val json = JSONObject(text)
            if (json.optInt("v") != 3) return null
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
            val options = json.optJSONArray("periods")
            val periods = if (options == null) {
                emptyList()
            } else {
                (0 until options.length()).mapNotNull { index ->
                    options.optJSONObject(index)?.let {
                        Period(
                            key = it.optString("key"),
                            tab = it.optString("tab"),
                            income = it.optString("in"),
                            incomeShort = it.optString("in_short"),
                            expense = it.optString("out"),
                            expenseShort = it.optString("out_short"),
                            net = it.optString("net"),
                            netShort = it.optString("net_short"),
                            netWord = it.optString("net_word"),
                            said = it.optString("said"),
                        )
                    }
                }
            }
            fun date(text: String): LocalDate? = text.takeIf { it.isNotBlank() }?.let {
                try {
                    LocalDate.parse(it)
                } catch (_: Exception) {
                    null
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
                zone = try {
                    ZoneId.of(json.optString("zone"))
                } catch (_: Exception) {
                    ZoneId.systemDefault()
                },
                day = date(json.optString("day")),
                week = date(json.optString("week")),
                label = json.optString("label"),
                hero = json.optString("hero"),
                sub = json.optString("sub"),
                described = json.optString("described"),
                period = json.optString("period"),
                periods = periods,
                keyIn = words.optString("in"),
                keyOut = words.optString("out"),
                yesterday = words.optString("yesterday"),
                unknown = words.optString("unknown"),
                stale = words.optString("stale"),
                chosen = words.optString("chosen"),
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

    val footer = Footer.of(context)
    val filled = snapshot != null && snapshot.months.isNotEmpty()
    val chosen = if (filled && !oneRow && heightDp >= FOOTER_FROM_DP && width >= footer.tabsWidth) {
        snapshot?.period(choices(context).getString(choiceKey(id), null))
    } else {
        null
    }

    val views = RemoteViews(context.packageName, R.layout.finance_widget)
    views.setOnClickPendingIntent(R.id.finance_widget_root, opensDashboard(context))
    views.setViewPadding(R.id.finance_widget_root, side, edge, side, edge)
    val described = listOfNotNull(
        snapshot?.described?.takeIf { filled && it.isNotBlank() },
        chosen?.said?.takeIf { it.isNotBlank() },
    ).joinToString(" ")
    views.setContentDescription(
        R.id.finance_widget_canvas,
        described.ifBlank { context.getString(R.string.finance_widget_empty) },
    )

    // Las opciones del pie: vistas transparentes encima del selector dibujado.
    views.setViewVisibility(R.id.finance_widget_tabs, if (chosen != null) View.VISIBLE else View.GONE)
    if (chosen != null && snapshot != null) {
        TABS.forEach { (key, view) ->
            val name = snapshot.periods.firstOrNull { it.key == key }?.tab ?: key
            views.setOnClickPendingIntent(view, choosePeriod(context, id, key))
            views.setContentDescription(view, if (key == chosen.key) "$name, ${snapshot.chosen}" else name)
        }
    }

    val face = Face.of(context)
    fun picture(night: Boolean): Bitmap {
        val pen = Pen(context, face, palette(context, night))
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        when {
            snapshot == null || !filled -> pen.empty(canvas, width, height, oneRow)
            oneRow -> pen.oneRow(canvas, width, height, snapshot)
            else -> pen.card(canvas, width, height, snapshot, chosen, footer)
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

/** Tocar una opción del pie la deja elegida en ese widget (una intención por widget y opción). */
private fun choosePeriod(context: Context, id: Int, key: String): PendingIntent {
    val intent = Intent(context, FinanceWidget::class.java)
        .setAction(ACTION_PERIOD)
        .setData(Uri.parse("vinabike-widget://finance/$id/$key"))
        .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
        .putExtra(EXTRA_PERIOD, key)
    return PendingIntent.getBroadcast(
        context,
        id,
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
 * Las medidas del pie, de `values/finance_widget.xml`: el dibujo y las vistas
 * que se tocan (`finance_widget.xml`) usan las mismas, así el selector
 * dibujado queda debajo de sus opciones.
 */
private class Footer(val height: Float, val tabs: List<Float>, val tabsBottom: Float) {
    val tabsWidth: Float get() = tabs.sum()

    companion object {
        fun of(context: Context): Footer {
            val resources = context.resources
            return Footer(
                height = resources.getDimension(R.dimen.finance_widget_footer),
                tabs = listOf(
                    R.dimen.finance_widget_tab_today,
                    R.dimen.finance_widget_tab_week,
                    R.dimen.finance_widget_tab_year,
                ).map { resources.getDimension(it) },
                tabsBottom = resources.getDimension(R.dimen.finance_widget_tabs_bottom),
            )
        }
    }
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
    val surface: Int,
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
        surface = themed.getColor(R.color.finance_widget_surface),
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
 * con lo que se cuenta, la hora y la marca en la esquina; lo que entró en el
 * mes en grande; lo que salió con la leyenda; las barras; y, cuando hay alto,
 * el pie con el selector y sus tres cifras.
 */
private class Pen(context: Context, private val face: Face, private val palette: Palette) {
    private val density = context.resources.displayMetrics.density
    private val spanish = Locale("es", "CL")
    private val updated = { snapshot: FinanceSnapshot -> snapshot.updatedText(context) }
    private val offline = !wasAnswered(context)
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

    /** La cifra grande: baja de tamaño, sin cortarse, hasta que cabe en [room]. */
    private fun hero(text: String, size: Float, room: Float): TextPaint {
        val hero = paint(face.semibold, size, palette.ink, spacing = -0.017f)
        var fitted = size
        while (fitted > 24f && hero.measureText(text) > room) {
            fitted -= 1f
            hero.textSize = dp(fitted)
        }
        return hero
    }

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

    fun card(
        canvas: Canvas,
        width: Int,
        height: Int,
        snapshot: FinanceSnapshot,
        chosen: FinanceSnapshot.Period?,
        footer: Footer,
    ) {
        val w = width.toFloat()
        // Arriba: lo que se cuenta («Entró en diciembre») y la hora en que se
        // armó a la izquierda; la marca en la esquina.
        val markWidth = canvas.mark(w, dp(0.5f), dp(15f))
        val room = if (markWidth > 0) w - markWidth - dp(12f) else w
        val month = snapshot.label.uppercase(spanish)
        val monthPaint = label()
        canvas.line(month, monthPaint, 0f, 0f, dp(16f), room)
        val stamp = updated(snapshot)
        if (stamp.isNotEmpty()) {
            val x = monthPaint.measureText(month) + dp(6f)
            val stampPaint = paint(face.medium, 11.5f, palette.ink3)
            // Sin conexión la hora es vieja por algo: se dice, entero o la parte que cabe.
            val words = if (offline) listOf("· ${snapshot.stale} · $stamp", "· ${snapshot.stale}") else listOf("· $stamp")
            val fits = words.firstOrNull { stampPaint.measureText(it) <= room - x } ?: words.last()
            canvas.line(fits, stampPaint, x, 0f, dp(16f), room - x)
        }

        canvas.line(snapshot.hero, hero(snapshot.hero, 36f, w), 0f, dp(16f), dp(40f), w)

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

        val bottom = if (chosen != null) height - footer.height else height.toFloat()
        bars(canvas, RectF(0f, dp(86f), w, bottom), snapshot.months)
        if (chosen != null) footer(canvas, w, height.toFloat(), snapshot, chosen, footer)
    }

    /**
     * El pie: el selector («Hoy», «Semana», «12 meses») con la opción elegida
     * rellena, y debajo lo que entró, salió y quedó en ella, en tres columnas.
     * El selector va donde quedan las vistas que se tocan: centrado 24 dp
     * sobre su borde de abajo (miden 48).
     */
    private fun footer(
        canvas: Canvas,
        w: Float,
        h: Float,
        snapshot: FinanceSnapshot,
        chosen: FinanceSnapshot.Period,
        footer: Footer,
    ) {
        val top = h - footer.height
        val rule = Paint().apply { color = palette.rule }
        canvas.drawRect(0f, top + dp(6f), w, top + dp(6f) + max(1f, dp(1f)), rule)

        val center = h - footer.tabsBottom - dp(24f)
        val pillTop = center - dp(14f)
        val pillBottom = center + dp(14f)
        val track = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = palette.trackNow }
        canvas.drawRoundRect(RectF(0f, pillTop, footer.tabsWidth, pillBottom), dp(14f), dp(14f), track)
        val thumb = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = palette.ink }
        val on = paint(face.semibold, 12.5f, palette.surface, align = Paint.Align.CENTER)
        val off = paint(face.semibold, 12.5f, palette.ink2, align = Paint.Align.CENTER)
        var x = 0f
        TABS.forEachIndexed { index, (key, _) ->
            val wide = footer.tabs[index]
            val name = snapshot.periods.firstOrNull { it.key == key }?.tab ?: ""
            val picked = key == chosen.key
            if (picked) {
                canvas.drawRoundRect(
                    RectF(x + dp(2f), pillTop + dp(2f), x + wide - dp(2f), pillBottom - dp(2f)),
                    dp(12f),
                    dp(12f),
                    thumb,
                )
            }
            canvas.line(name, if (picked) on else off, x + wide / 2, pillTop, dp(28f), wide - dp(10f))
            x += wide
        }

        val column = w / 3
        val value = paint(face.semibold, 16f, palette.ink)
        val word = paint(face.medium, 11.5f, palette.ink3)
        val full = listOf(chosen.income, chosen.expense, chosen.net)
        val short = listOf(chosen.incomeShort, chosen.expenseShort, chosen.netShort)
        val values = if (full.all { value.measureText(it) <= column - dp(10f) }) full else short
        val words = listOf(snapshot.keyIn, snapshot.keyOut, chosen.netWord)
        val valuesTop = pillBottom + dp(6f)
        values.forEachIndexed { index, text ->
            canvas.line(text, value, column * index, valuesTop, dp(18f), column - dp(10f))
            canvas.line(words[index], word, column * index, valuesTop + dp(18f), dp(14f), column - dp(10f))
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
        canvas.line(snapshot.hero, hero(snapshot.hero, 30f, column), 0f, top + dp(18f), dp(34f), column)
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
