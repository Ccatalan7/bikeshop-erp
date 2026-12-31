package com.vinabike.erp

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val updateChannelName = "com.vinabike.erp/android_update"
    private val htmlPdfChannelName = "com.vinabike.erp/html_pdf_renderer"
    private val incomingShareChannelName = "com.vinabike.erp/incoming_share"
    private val mediaCompressorChannelName = "com.vinabike.erp/media_compressor"
    private val publicDownloadsChannelName = "com.vinabike.erp/public_downloads"
    private val homeWidgetChannelName = "com.vinabike.erp/home_widget"
    private val phoneLockChannelName = "com.vinabike.erp/phone_lock"
    private var videoCompressor: VideoCompressor? = null
    private var pendingInstallerPath: String? = null
    private var incomingShareChannel: MethodChannel? = null
    private var htmlPdfRenderer: HtmlPdfRenderer? = null

    /**
     * «Atrás» en la primera pantalla deja la app en segundo plano, como las demás del teléfono.
     * Cerrarla botaba lo abierto y obligaba a partir de cero la próxima vez.
     */
    override fun popSystemNavigator(): Boolean = moveTaskToBack(true)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        PhoneHandoffReceiver.arrived(this, intent)

        configureHtmlPdfRenderer(flutterEngine)
        configureIncomingShare(flutterEngine)
        configureMediaCompressor(flutterEngine)
        configurePublicDownloads(flutterEngine)
        configureHomeWidget(flutterEngine)
        configurePhoneLock(flutterEngine)
        ChatNotices.listen(applicationContext, flutterEngine.dartExecutor.binaryMessenger)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            updateChannelName,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "getInstalledVersionCode" -> {
                    result.success(installedVersionCode())
                }

                // Con esto un botón de una notificación contesta sin abrir la app.
                "rememberServer" -> {
                    ErpServer.remember(
                        applicationContext,
                        url = call.argument<String>("url")!!,
                        apiKey = call.argument<String>("apiKey")!!,
                    )
                    result.success(null)
                }

                "getDeviceName" -> {
                    result.success(
                        Settings.Global.getString(contentResolver, "device_name")
                            ?: Build.MODEL,
                    )
                }

                "installApk" -> {
                    val apkPath = call.argument<String>("path")
                    if (apkPath.isNullOrBlank()) {
                        result.error(
                            "invalid_path",
                            "The downloaded APK path is missing.",
                            null,
                        )
                        return@setMethodCallHandler
                    }

                    try {
                        val apk = validatedUpdateFile(apkPath)
                        if (
                            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            pendingInstallerPath = apk.path
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                ),
                            )
                            result.success("permission_requested")
                        } else {
                            openSystemInstaller(apk)
                            result.success("installer_opened")
                        }
                    } catch (error: Exception) {
                        result.error(
                            "install_failed",
                            error.message ?: "Android could not open the installer.",
                            null,
                        )
                    }
                }

                else -> result.notImplemented()
            }
        }
    }

    private fun configureHtmlPdfRenderer(flutterEngine: FlutterEngine) {
        val renderer = htmlPdfRenderer ?: HtmlPdfRenderer(applicationContext).also {
            htmlPdfRenderer = it
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            htmlPdfChannelName,
        ).setMethodCallHandler { call, result ->
            if (call.method != "renderHtml") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val html = call.argument<String>("html")
            val viewportWidth = call.argument<Double>("viewportWidth")
            val viewportHeight = call.argument<Double>("viewportHeight")
            if (html.isNullOrBlank() || viewportWidth == null || viewportHeight == null) {
                result.error(
                    "invalid_html_pdf_request",
                    "Faltan los datos necesarios para generar el PDF.",
                    null,
                )
                return@setMethodCallHandler
            }

            renderer.render(
                html = html,
                viewportWidthPoints = viewportWidth,
                viewportHeightPoints = viewportHeight,
                readySelector = call.argument<String>("readySelector"),
                readyFlag = call.argument<String>("readyFlag"),
                timeoutMillis = (call.argument<Number>("timeoutMillis")?.toLong() ?: 25_000L),
                result = object : HtmlPdfRenderer.Result {
                    override fun onSuccess(document: ByteArray) {
                        result.success(document)
                    }

                    override fun onError(code: String, message: String) {
                        result.error(code, message, null)
                    }
                },
            )
        }
    }

    /**
     * Lo que otra app compartió llega por [IncomingShareReceiverActivity], que
     * ya dejó el lote en [IncomingShareStore]. Dart lo pide al arrancar y cada
     * vez que este canal le avisa; el intent nunca trae rutas.
     */
    private fun configureIncomingShare(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            incomingShareChannelName,
        )
        incomingShareChannel = channel
        IncomingShareStore.sweepStale(applicationContext)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "takePendingShare" -> {
                    result.success(IncomingShareStore.take()?.toChannelMap())
                }

                "releaseShare" -> {
                    val batchId = call.argument<String>("id")
                    if (!batchId.isNullOrBlank()) {
                        IncomingShareStore.release(applicationContext, batchId)
                    }
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
    }

    /**
     * Comprime un video que ya está dentro del ERP (lote compartido o archivo
     * elegido en el chat) para que quepa en WhatsApp. Sólo archivos de las
     * carpetas propias de la app: el canal no lee rutas ajenas.
     */
    private fun configureMediaCompressor(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            mediaCompressorChannelName,
        )
        val compressor = videoCompressor ?: VideoCompressor(applicationContext).also {
            videoCompressor = it
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "compressVideo" -> {
                    val id = call.argument<String>("id")
                    val path = call.argument<String>("path")
                    val maxBytes = call.argument<Number>("maxBytes")?.toLong()
                    val input = path?.let { File(it).canonicalFile }
                    if (id.isNullOrBlank() || input == null || maxBytes == null ||
                        !input.isFile || !isInsideAppStorage(input)
                    ) {
                        result.error("invalid_input", "Video no disponible.", null)
                        return@setMethodCallHandler
                    }
                    compressor.compress(id, input, maxBytes, object : VideoCompressor.Callback {
                        override fun onProgress(percent: Int) {
                            channel.invokeMethod(
                                "compressProgress",
                                mapOf("id" to id, "percent" to percent),
                            )
                        }

                        override fun onDone(output: File) {
                            result.success(
                                mapOf("path" to output.path, "sizeBytes" to output.length()),
                            )
                        }

                        override fun onError(code: String, message: String) {
                            result.error(code, message, null)
                        }
                    })
                }

                "cancel" -> {
                    call.argument<String>("id")?.let(compressor::cancel)
                    result.success(null)
                }

                else -> result.notImplemented()
            }
        }
    }

    /**
     * Deja en «Descargas» del teléfono un archivo que Dart ya escribió en la
     * caché de la app. Sólo archivos de las carpetas propias de la app, y la
     * copia corre fuera del hilo principal: un respaldo pesa decenas de MB.
     */
    private fun configurePublicDownloads(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            publicDownloadsChannelName,
        ).setMethodCallHandler { call, result ->
            if (call.method != "save") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val source = call.argument<String>("path")?.let { File(it).canonicalFile }
            val fileName = call.argument<String>("fileName")
            val mimeType = call.argument<String>("mimeType")
            if (source == null || fileName.isNullOrBlank() ||
                !source.isFile || !isInsideAppStorage(source)
            ) {
                result.error("invalid_input", "Archivo no disponible.", null)
                return@setMethodCallHandler
            }

            Thread {
                val outcome = runCatching {
                    PublicDownloads.save(applicationContext, source, fileName, mimeType)
                }
                runOnUiThread {
                    outcome.fold(
                        onSuccess = { path -> result.success(path) },
                        onFailure = { error ->
                            result.error(
                                "save_failed",
                                error.message ?: "No se pudo guardar en Descargas.",
                                null,
                            )
                        },
                    )
                }
            }.start()
        }
    }

    private fun isInsideAppStorage(file: File): Boolean =
        listOf(cacheDir, filesDir, noBackupFilesDir).any { root ->
            file.path.startsWith("${root.canonicalPath}${File.separator}")
        }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        PhoneHandoffReceiver.arrived(this, intent)
        if (
            intent.action == IncomingShareStore.ACTION_INCOMING_SHARE &&
            IncomingShareStore.hasPending()
        ) {
            incomingShareChannel?.invokeMethod("shareReceived", null)
        }
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) PhoneHandoffReceiver.seen(this)
    }

    override fun onResume() {
        super.onResume()

        val path = pendingInstallerPath ?: return
        if (
            Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            packageManager.canRequestPackageInstalls()
        ) {
            pendingInstallerPath = null
            window.decorView.post {
                runCatching {
                    openSystemInstaller(validatedUpdateFile(path))
                }
            }
        }
    }

    private fun validatedUpdateFile(rawPath: String): File {
        val apk = File(rawPath).canonicalFile
        val cacheRoot = cacheDir.canonicalFile
        val isInsideCache =
            apk.path.startsWith("${cacheRoot.path}${File.separator}")

        require(isInsideCache) {
            "The APK must be inside the application cache."
        }
        require(apk.isFile && apk.name.endsWith(".apk", ignoreCase = true)) {
            "The downloaded APK is missing or invalid."
        }

        return apk
    }

    @Suppress("DEPRECATION")
    private fun installedVersionCode(): Long {
        val packageInfo = packageManager.getPackageInfo(packageName, 0)
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            packageInfo.longVersionCode
        } else {
            packageInfo.versionCode.toLong()
        }
    }

    private fun openSystemInstaller(apk: File) {
        val contentUri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            apk,
        )
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(
                contentUri,
                "application/vnd.android.package-archive",
            )
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    /** El widget de ingresos y gastos: la app le pasa lo que muestra (FinanceWidget.kt). */
    private fun configureHomeWidget(flutterEngine: FlutterEngine) {
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            homeWidgetChannelName,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isLinked" -> {
                    val link = call.arguments as? Map<*, *> ?: emptyMap<String, String>()
                    result.success(
                        FinanceWidgetFeed.isLinked(
                            applicationContext,
                            user = link["user"] as? String ?: "",
                            apiKey = link["apiKey"] as? String ?: "",
                        ),
                    )
                }

                "connect" -> {
                    val link = call.arguments as? Map<*, *> ?: emptyMap<String, String>()
                    FinanceWidgetFeed.connect(
                        applicationContext,
                        user = link["user"] as String,
                        url = link["url"] as String,
                        apiKey = link["apiKey"] as String,
                        key = link["key"] as String,
                    )
                    result.success(null)
                }

                "look" -> {
                    FinanceWidgetFeed.look(applicationContext)
                    result.success(null)
                }

                "disconnect" -> {
                    FinanceWidgetFeed.disconnect(applicationContext)
                    result.success(null)
                }

                "canPin" -> result.success(FinanceWidget.canPin(applicationContext))
                "pin" -> result.success(FinanceWidget.pin(applicationContext))
                else -> result.notImplemented()
            }
        }
    }

    /** Confirmar en este teléfono la entrada al computador del taller (PhoneLock.kt). */
    private fun configurePhoneLock(flutterEngine: FlutterEngine) {
        val lock = PhoneLock(this)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            phoneLockChannelName,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "kind" -> result.success(lock.kind())
                "key" -> result.success(lock.key(call.argument<String>("user")!!))
                "sign" -> lock.sign(
                    user = call.argument<String>("user")!!,
                    fresh = call.argument<Boolean>("new") == true,
                    id = call.argument<String>("id")!!,
                    challenge = call.argument<String>("challenge")!!,
                    number = call.argument<Int>("number")!!,
                    title = call.argument<String>("title")!!,
                    subtitle = call.argument<String>("subtitle")!!,
                    cancel = call.argument<String>("cancel")!!,
                    answer = object : PhoneLock.Answer {
                        override fun signed(proof: Map<String, String>) = result.success(proof)

                        // Sin el motivo de Android: no le sirve a nadie y no se escribe.
                        override fun failed(why: String) = result.error(why, null, null)
                    },
                )
                else -> result.notImplemented()
            }
        }
    }
}
