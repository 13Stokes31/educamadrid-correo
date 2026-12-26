#ifndef BUZON_TRAY_H_
#define BUZON_TRAY_H_

#include <gio/gio.h>

// Icono junto al reloj mientras la ventana está escondida. Usa el protocolo del escritorio
// (StatusNotifierItem, el de KDE) directamente por D-Bus, sin más bibliotecas.

typedef void (*TrayOpen)(gpointer data, const gchar* token);
typedef void (*TrayQuit)(gpointer data);

// Devuelve FALSE, y no hace nada, si el escritorio no tiene dónde ponerlo. Si después lo
// rechaza, llama a `open`.
gboolean tray_show(TrayOpen open, TrayQuit quit, gpointer data);
void tray_hide();

// Mensajes sin leer: es el número del icono.
void tray_unread(gint64 count);

#endif  // BUZON_TRAY_H_
