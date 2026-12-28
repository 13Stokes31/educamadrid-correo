#ifndef RUNNER_TRAY_H_
#define RUNNER_TRAY_H_

#include <windows.h>

#include <cstdint>

// Icono junto al reloj mientras la ventana está escondida, con los mismos dibujos que en
// Linux: los de tool/icono/bandeja.py.

// Falso si no se ha podido poner: sin él no habría cómo volver a la ventana.
bool TrayShow(HWND window);
void TrayHide();

// Mensajes sin leer: es el número del icono.
void TrayUnread(int64_t count);

// Lo que se ha elegido en el icono, según el mensaje que recibe la ventana.
enum class TrayAct { kNone, kOpen, kQuit };
TrayAct TrayHandle(HWND window, UINT message, WPARAM wparam, LPARAM lparam);

#endif  // RUNNER_TRAY_H_
