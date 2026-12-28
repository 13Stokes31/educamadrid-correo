package org.proyectocorreo.buzon

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.os.SystemClock
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

// Mira el correo cada cierto tiempo, aunque Buzón esté cerrado, y manda a la papelera lo que se
// elimina desde un aviso. Android decide el momento exacto. El trabajo lo hacen `checkMail` y
// `trashMail`, en lib/notices.dart, sin pantalla.
class MailJob : JobService() {
    private val main = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var params: JobParameters? = null
    // De uno en uno: todos abren la copia local de las cuentas.
    private val waiting = ArrayDeque<JobParameters>()

    override fun onStartJob(params: JobParameters): Boolean {
        waiting.addLast(params)
        if (this.params == null) next()
        return true
    }

    private fun next() {
        val params = waiting.removeFirstOrNull() ?: return
        this.params = params
        main.postAtTime({ finish(params) }, params, SystemClock.uptimeMillis() + LIMIT)
        // El mensaje que hay que eliminar. Si no lo hay, toca mirar el correo.
        val id = params.extras.getString(Notices.OPENED)
        // Si la aplicación sigue en marcha, lo hace ella, que ya tiene abiertas las cuentas.
        val open = MainActivity.notices
        if (open != null) {
            open.invokeMethod(if (id == null) "revisar" else "eliminar", id, object : MethodChannel.Result {
                override fun success(result: Any?) = finish(params)
                override fun error(code: String, message: String?, details: Any?) = finish(params)
                override fun notImplemented() = finish(params)
            })
            return
        }
        val engine = FlutterEngine(applicationContext).also { this.engine = it }
        val messenger = engine.dartExecutor.binaryMessenger
        val notices = Notices(applicationContext)
        MethodChannel(messenger, "buzon/avisos").setMethodCallHandler { call, result ->
            if (call.method == "listo") {
                result.success(null)
                finish(params)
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
                if (id == null) "checkMail" else "trashMail",
            ),
            listOfNotNull(id),
        )
    }

    // Android lo corta, por ejemplo porque se ha ido la red. Mirar el correo ya tocará otra
    // vez; eliminar hay que repetirlo.
    override fun onStopJob(params: JobParameters): Boolean {
        waiting.removeAll { it.jobId == params.jobId }
        if (this.params?.jobId == params.jobId) close()
        return params.jobId != ID
    }

    private fun finish(done: JobParameters) {
        if (params !== done) return
        close()
        jobFinished(done, false)
    }

    private fun close() {
        main.removeCallbacksAndMessages(params)
        params = null
        // No desde dentro de una llamada suya, y antes de empezar con lo siguiente.
        engine?.let { main.post(it::destroy) }
        engine = null
        main.post { if (params == null) next() }
    }

    override fun onDestroy() {
        waiting.clear()
        super.onDestroy()
    }

    companion object {
        private const val ID = 1
        private const val EVERY = 15 * 60_000L
        private const val LIMIT = 2 * 60_000L

        // Uno por mensaje, cuando haya red y aunque se apague el móvil mientras tanto.
        fun trash(context: Context, id: String) {
            context.getSystemService(JobScheduler::class.java).schedule(
                JobInfo.Builder(ID + 1 + (id.hashCode() and 0xffffff), ComponentName(context, MailJob::class.java))
                    .setExtras(PersistableBundle().apply { putString(Notices.OPENED, id) })
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPersisted(true)
                    .build(),
            )
        }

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
