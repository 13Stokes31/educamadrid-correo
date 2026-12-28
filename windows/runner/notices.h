#ifndef RUNNER_NOTICES_H_
#define RUNNER_NOTICES_H_

#include <windows.h>

#include <string>

// Avisos de correo nuevo, con las notificaciones de Windows.

// Al pulsar un aviso, `window` recibe este mensaje. En LPARAM va un `std::string*` con su
// identificador, y quien lo recibe lo borra.
constexpr UINT kNoticeMessage = WM_APP + 2;

// Falso si Windows no deja avisar.
bool NoticesReady(HWND window);
bool NoticeShow(const std::string& id, const std::string& title, const std::string& body);
void NoticesClear();

#endif  // RUNNER_NOTICES_H_
