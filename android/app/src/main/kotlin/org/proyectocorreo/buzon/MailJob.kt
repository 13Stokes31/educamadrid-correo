package org.proyectocorreo.buzon

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

// Mira el correo cada cierto tiempo, aunque Buzón esté cerrado. Android decide el momento
// exacto. El trabajo lo hace `checkMail`, en lib/notices.dart, sin pantalla.
class MailJob : JobService() {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var params: JobParameters? = null

    override fun onStartJob(params: JobParameters): Boolean {
        this.params = params
        main.postDelayed(::finish, LIMIT)
        // Si la aplicación sigue en marcha, lo hace ella, que ya tiene abiertas las cuentas.
        val open = MainActivity.notices
        if (open != null) {
            open.invokeMethod("revisar", null, object : MethodChannel.Result {
                override fun success(result: Any?) = finish()
                override fun error(code: String, message: String?, details: Any?) = finish()
                override fun notImplemented() = finish()
            })
            return true
        }
        val engine = FlutterEngine(applicationContext).also { this.engine = it }
        val messenger = engine.dartExecutor.binaryMessenger
        val notices = Notices(applicationContext)
        MethodChannel(messenger, "buzon/avisos").setMethodCallHandler { call, result ->
            if (call.method == "listo") {
                result.success(null)
                finish()
            } else if (!notices.handle(call, result)) {
                result.notImplemented()
            }
        }
        MethodChannel(messenger, "buzon/adjuntos").setMethodCallHandler { call, result ->
            if (call.method == "carpeta") result.success(noBackupFilesDir.path) else result.notImplemented()
        }
        engine.dartExecutor.executeDartEntrypoint(
            DartExecutor.DartEntrypoint(
                FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                "package:buzon/notices.dart",
                "checkMail",
            ),
        )
        return true
    }

    // Android lo corta, por ejemplo porque se ha ido la red. Ya tocará otra vez.
    override fun onStopJob(params: JobParameters): Boolean {
        close()
        return false
    }

    private fun finish() {
        val done = params ?: return
        close()
        jobFinished(done, false)
    }

    private fun close() {
        params = null
        main.removeCallbacksAndMessages(null)
        // No desde dentro de una llamada suya.
        engine?.let { main.post(it::destroy) }
        engine = null
    }

    companion object {
        private const val ID = 1
        private const val EVERY = 15 * 60_000L
        private const val LIMIT = 2 * 60_000L

        fun schedule(context: Context, on: Boolean) {
            val jobs = context.getSystemService(JobScheduler::class.java)
            if (!on) {
                jobs.cancel(ID)
                return
            }
            // Volver a programarlo empezaría a contar otra vez.
            if (jobs.allPendingJobs.any { it.id == ID }) return
            jobs.schedule(
                JobInfo.Builder(ID, ComponentName(context, MailJob::class.java))
                    .setPeriodic(EVERY)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setRequiresBatteryNotLow(true)
                    // También después de apagar y encender el móvil.
                    .setPersisted(true)
                    .build(),
            )
        }
    }
}
