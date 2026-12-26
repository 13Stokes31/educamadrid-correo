#ifndef BUZON_TRAY_H_
#define BUZON_TRAY_H_

#include <gio/gio.h>

// Icono junto al reloj mientras la ventana está escondida. Usa el protocolo del escritorio
// (StatusNotifierItem, el de KDE) directamente por D-Bus, sin más bibliotecas.

typedef void (*TrayOpen)(gpointer data, const gchar* token);
typedef void (*TrayQuit)(gpointer data);

// Dibujo de Buzón, de `side` píxeles de lado: 16, 22, 24, 32, 48, 64, 128 o 256.
gchar* icon_file(int side);

// Devuelve FALSE, y no hace nada, si el escritorio no tiene dónde ponerlo. Si después lo
// rechaza, llama a `open`.
gboolean tray_show(TrayOpen open, TrayQuit quit, gpointer data);
void tray_hide();

#endif  // BUZON_TRAY_H_
