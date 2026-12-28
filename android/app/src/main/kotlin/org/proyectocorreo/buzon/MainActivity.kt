package org.proyectocorreo.buzon

import android.Manifest
import android.app.Activity
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import android.webkit.MimeTypeMap
import androidx.annotation.RequiresApi
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

// Abrir y guardar adjuntos, abrir enlaces y los avisos. En Android los adjuntos no se abren con
// rutas, sino dando permiso para cada archivo. Lo llaman lib/attachments.dart,
// lib/message.dart y lib/notices.dart.
class MainActivity : FlutterActivity() {
    // `data`: el contenido de cada archivo, por su nombre. Con varios se elige una carpeta.
    private class Saving(val data: List<Pair<String, ByteArray>>, val result: MethodChannel.Result)

    // Lo que se está guardando, mientras se elige el sitio.
    private var saving: Saving? = null
    // Quien espera a que se conteste si se quieren avisos.
    private var asking: MethodChannel.Result? = null
    private val copies get() = File(cacheDir, "adjuntos")

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Android cierra sin avisar: se borra lo que quedara de la vez anterior.
        copies.deleteRecursively()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "buzon/adjuntos")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "abrir" -> {
                            open(call.argument("name")!!, call.argument("data")!!)
                            result.success(null)
                        }
                        "guardar" -> {
                            val name = call.argument<String>("name")!!
                            save(name, Saving(listOf(name to call.argument<ByteArray>("data")!!), result))
                        }
                        "guardarTodo" -> {
                            val names = call.argument<List<String>>("names")!!
                            val all = names.zip(call.argument<List<ByteArray>>("data")!!)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                                thread {
                                    val done = download(all)
                                    runOnUiThread {
                                        if (done) result.success("Descargas") else result.error("adjunto", null, null)
                                    }
                                }
                            } else {
                                saveAll(Saving(all, result))
                            }
                        }
                        "enlace" -> {
                            browse(Uri.parse(call.argument("url")!!))
                            result.success(null)
                        }
                        // Para la copia cifrada de los correos. Android no la incluye en
                        // sus copias de seguridad.
                        "carpeta" -> result.success(noBackupFilesDir.path)
                        // Con datos del móvil no se descarga nada que no se haya pedido.
                        "datos" -> result.success(
                            getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered,
                        )
                        "limpiar" -> result.success(copies.deleteRecursively())
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    // Sin detalles: podrían llevar el nombre del archivo.
                    result.error("adjunto", null, null)
                }
            }
        val show = Notices(applicationContext)
        notices = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "buzon/avisos").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "permiso" -> if (call.arguments == true) ask(show, result) else result.success(show.allowed)
                    "pulsado" -> result.success(opened(intent))
                    else -> if (!show.handle(call, result)) result.notImplemented()
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        notices = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    // Qué se ha pulsado en un aviso, y de qué mensaje era. Solo una vez.
    private fun opened(intent: Intent?): List<String>? {
        val id = intent?.getStringExtra(Notices.OPENED) ?: return null
        intent.removeExtra(Notices.OPENED)
        return intent.action?.let { listOf(it, id) }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        opened(intent)?.let { (what, id) -> notices?.invokeMethod(what, id) }
    }

    // Desde Android 13 hay que pedir permiso para avisar.
    private fun ask(show: Notices, result: MethodChannel.Result) {
        val permission = Manifest.permission.POST_NOTIFICATIONS
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(show.allowed)
            return
        }
        asking?.success(false)
        asking = result
        requestPermissions(arrayOf(permission), NOTICES)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != NOTICES) return
        asking?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asking = null
    }

    private fun type(name: String) =
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase())
            ?: "application/octet-stream"

    private fun open(name: String, data: ByteArray) {
        val folder = File(copies, System.nanoTime().toString()).apply { mkdirs() }
        val file = File(folder, name)
        file.writeBytes(data)
        val uri = FileProvider.getUriForFile(this, "$packageName.adjuntos", file)
        // Solo lectura: lo que se escribiera en esta copia se perdería al cerrar.
        startActivity(
            Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, type(name))
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
        )
    }

    // Solo páginas web: un enlace no debe poner en marcha otra aplicación.
    private fun browse(url: Uri) {
        require(url.scheme == "https" || url.scheme == "http")
        startActivity(Intent(Intent.ACTION_VIEW, url).addCategory(Intent.CATEGORY_BROWSABLE))
    }

    private fun save(name: String, next: Saving) {
        saving?.result?.success(false)
        saving = null
        @Suppress("DEPRECATION")
        startActivityForResult(
            Intent(Intent.ACTION_CREATE_DOCUMENT)
                .addCategory(Intent.CATEGORY_OPENABLE)
                .setType(type(name))
                .putExtra(Intent.EXTRA_TITLE, name),
            SAVE,
        )
        saving = next
    }

    // Desde Android 10 se puede escribir en Descargas sin permiso ni preguntas. Elegir la
    // carpeta confundía: Android no deja escoger Descargas, solo una que haya dentro. Si ya hay
    // un archivo que se llame igual, le cambia el nombre al nuevo.
    @RequiresApi(Build.VERSION_CODES.Q)
    private fun download(all: List<Pair<String, ByteArray>>): Boolean {
        val made = mutableListOf<Uri>()
        return runCatching {
            for ((name, data) in all) {
                val about = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                    put(MediaStore.MediaColumns.MIME_TYPE, type(name))
                    put(MediaStore.MediaColumns.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                    // Nadie más lo ve hasta que está entero.
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, about)!!
                made += uri
                check(write(uri, data))
            }
            val ready = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            for (uri in made) check(contentResolver.update(uri, ready, null, null) == 1)
        }.onFailure {
            for (uri in made) runCatching { contentResolver.delete(uri, null, null) }
        }.isSuccess
    }

    // Antes de Android 10 hay que elegir la carpeta.
    private fun saveAll(next: Saving) {
        saving?.result?.success(false)
        saving = null
        @Suppress("DEPRECATION")
        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE), SAVE_ALL)
        saving = next
    }

    // Android cambia el nombre si ya hay un archivo que se llame igual.
    private fun writeAll(tree: Uri, all: List<Pair<String, ByteArray>>) = runCatching {
        val folder = DocumentsContract.buildDocumentUriUsingTree(tree, DocumentsContract.getTreeDocumentId(tree))
        for ((name, data) in all) {
            val file = DocumentsContract.createDocument(contentResolver, folder, type(name), name)!!
            check(write(file, data))
        }
    }.isSuccess

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE && requestCode != SAVE_ALL) return
        val current = saving
        saving = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            current?.result?.success(false)
            return
        }
        thread {
            val done = current != null &&
                if (requestCode == SAVE_ALL) writeAll(uri, current.data) else write(uri, current.data[0].second)
            // El archivo ya existe, vacío: mejor ninguno que uno que parezca bueno.
            if (!done && requestCode == SAVE) runCatching { DocumentsContract.deleteDocument(contentResolver, uri) }
            runOnUiThread {
                if (done) current?.result?.success(true) else current?.result?.error("adjunto", null, null)
            }
        }
    }

    private fun write(uri: Uri, data: ByteArray) = runCatching {
        contentResolver.openOutputStream(uri, "wt")!!.use { it.write(data) }
    }.isSuccess

    companion object {
        private const val SAVE = 1
        private const val NOTICES = 2
        private const val SAVE_ALL = 3

        // Con la aplicación en marcha, por aquí se le pide que mire el correo.
        var notices: MethodChannel? = null
            private set
    }
}
