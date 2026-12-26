package org.proyectocorreo.buzon

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.DocumentsContract
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

// Abrir y guardar adjuntos, y abrir enlaces. En Android los adjuntos no se abren con
// rutas, sino dando permiso para cada archivo. Lo llaman lib/attachments.dart y
// lib/message.dart.
class MainActivity : FlutterActivity() {
    private class Saving(val data: ByteArray, val result: MethodChannel.Result)

    // Lo que se está guardando, mientras se elige el sitio.
    private var saving: Saving? = null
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
                        "guardar" -> save(call.argument("name")!!, Saving(call.argument("data")!!, result))
                        "enlace" -> {
                            browse(Uri.parse(call.argument("url")!!))
                            result.success(null)
                        }
                        // Para la copia cifrada de los correos. Android no la incluye en
                        // sus copias de seguridad.
                        "carpeta" -> result.success(noBackupFilesDir.path)
                        "limpiar" -> result.success(copies.deleteRecursively())
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    // Sin detalles: podrían llevar el nombre del archivo.
                    result.error("adjunto", null, null)
                }
            }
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

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != SAVE) return
        val current = saving
        saving = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            current?.result?.success(false)
            return
        }
        thread {
            val done = current != null && write(uri, current.data)
            // El archivo ya existe, vacío: mejor ninguno que uno que parezca bueno.
            if (!done) runCatching { DocumentsContract.deleteDocument(contentResolver, uri) }
            runOnUiThread {
                if (done) current?.result?.success(true) else current?.result?.error("adjunto", null, null)
            }
        }
    }

    private fun write(uri: Uri, data: ByteArray) = runCatching {
        contentResolver.openOutputStream(uri, "wt")!!.use { it.write(data) }
    }.isSuccess

    private companion object {
        const val SAVE = 1
    }
}
