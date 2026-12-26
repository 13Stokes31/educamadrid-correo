package org.proyectocorreo.buzon

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

// Avisos de correo nuevo. Los pide lib/notices.dart, con la aplicación abierta
// (MainActivity) o cerrada (MailJob).
class Notices(private val context: Context) {
    private val manager = context.getSystemService(NotificationManager::class.java)
    val allowed get() = manager.areNotificationsEnabled()

    // Devuelve si sabía hacerlo.
    fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "avisar" -> show(call.argument("id")!!, call.argument("title")!!, call.argument("body")!!, call.argument("count")!!)
            // Todos: pueden quedar algunos de cuando la aplicación estaba cerrada.
            "quitar" -> manager.cancelAll()
            "vigilar" -> MailJob.schedule(context, call.arguments as Boolean)
            else -> return false
        }
        result.success(null)
        return true
    }

    private fun show(id: String, title: String, body: String, count: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Correo nuevo", NotificationManager.IMPORTANCE_DEFAULT),
            )
        }
        val open = PendingIntent.getActivity(
            context,
            0,
            // La dirección solo sirve para que cada aviso tenga la suya.
            Intent(context, MainActivity::class.java)
                .setData(Uri.fromParts("buzon", id, null))
                .putExtra(OPENED, id)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notice = builder().setContentTitle(title)
            .setContentText(body.lineSequence().first())
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(open)
            .setAutoCancel(true)
            // Para los móviles que ponen un número en el icono de la aplicación.
            .setNumber(count)
            // Con la pantalla bloqueada, si el móvil esconde lo privado, no se dice de quién es.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(builder().setContentTitle("Correo nuevo").build())
            .build()
        manager.notify(id, 0, notice)
    }

    @Suppress("DEPRECATION")
    private fun builder() =
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(context, CHANNEL) else Notification.Builder(context))
            .setSmallIcon(R.drawable.ic_aviso)
            .setColor(0xff2149c1.toInt())
            .setCategory(Notification.CATEGORY_EMAIL)

    companion object {
        const val OPENED = "aviso"
        private const val CHANNEL = "correo"
    }
}
