package org.proyectocorreo.buzon

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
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
        val notice = builder()
        // Con varios mensajes a la vez no se sabría a cuál.
        if (count == 1) {
            notice.addAction(button("Responder", opens(id, "responder")).build())
            val trash = PendingIntent.getBroadcast(
                context,
                0,
                press(NoticeTrash::class.java, id, "eliminar"),
                FLAGS,
            )
            notice.addAction(
                button("Eliminar", trash).apply {
                    // Con el móvil bloqueado, antes hay que desbloquearlo.
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) setAuthenticationRequired(true)
                }.build(),
            )
        }
        notice.setContentTitle(title)
            .setContentText(body.lineSequence().first())
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(opens(id, "abrir"))
            .setAutoCancel(true)
            // Para los móviles que ponen un número en el icono de la aplicación.
            .setNumber(count)
            // Con la pantalla bloqueada, si el móvil esconde lo privado, no se dice de quién es.
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(builder().setContentTitle("Correo nuevo").build())
        manager.notify(id, 0, notice.build())
    }

    // Lo que se pulsa se llama como lo que se le pide a Dart. La dirección solo sirve para que
    // cada aviso tenga la suya.
    private fun press(target: Class<*>, id: String, what: String) = Intent(context, target)
        .setAction(what)
        .setData(Uri.fromParts("buzon", id, null))
        .putExtra(OPENED, id)

    private fun opens(id: String, what: String) = PendingIntent.getActivity(
        context,
        0,
        press(MainActivity::class.java, id, what)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
        FLAGS,
    )

    // Android ya no enseña el dibujo de los botones, pero lo pide.
    private fun button(label: String, does: PendingIntent) =
        Notification.Action.Builder(Icon.createWithResource(context, R.drawable.ic_aviso), label, does)

    @Suppress("DEPRECATION")
    private fun builder() =
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(context, CHANNEL) else Notification.Builder(context))
            .setSmallIcon(R.drawable.ic_aviso)
            .setColor(0xff2149c1.toInt())
            .setCategory(Notification.CATEGORY_EMAIL)

    companion object {
        const val OPENED = "aviso"
        private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        private const val CHANNEL = "correo"
    }
}

// «Eliminar» en un aviso. Se quita ya, y el mensaje se manda a la papelera cuando haya red.
class NoticeTrash : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra(Notices.OPENED) ?: return
        context.getSystemService(NotificationManager::class.java).cancel(id, 0)
        MailJob.trash(context, id)
    }
}
