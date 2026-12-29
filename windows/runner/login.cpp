#include "login.h"

#include <windows.h>

#include <string>

namespace {

constexpr wchar_t kRun[] = L"Software\\Microsoft\\Windows\\CurrentVersion\\Run";
// Lo que se desactiva en el Administrador de tareas sigue en `kRun` y se apunta aquí.
constexpr wchar_t kApproved[] =
    L"Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\StartupApproved\\Run";
// También está en windows/instalador/buzon.iss, que lo quita al desinstalar.
constexpr wchar_t kName[] = L"org.proyectocorreo.buzon";

std::wstring Command() {
  wchar_t path[MAX_PATH * 4] = L"";
  // El portable abre una copia que cambia de carpeta con cada versión: vale el suyo.
  const DWORD size = ::GetEnvironmentVariableW(L"BUZON_PORTABLE", path, ARRAYSIZE(path));
  if (size == 0 || size >= ARRAYSIZE(path)) {
    ::GetModuleFileNameW(nullptr, path, ARRAYSIZE(path));
  }
  return L"\"" + std::wstring(path) + L"\" " + kQuietOrder;
}

bool TurnedOff() {
  BYTE state[32] = {};
  DWORD size = sizeof(state);
  return ::RegGetValueW(HKEY_CURRENT_USER, kApproved, kName, RRF_RT_REG_BINARY, nullptr, state,
                        &size) == ERROR_SUCCESS &&
         (state[0] & 1) != 0;
}

}  // namespace

bool OpensAtLogin() {
  wchar_t saved[MAX_PATH * 5] = L"";
  DWORD size = sizeof(saved);
  return ::RegGetValueW(HKEY_CURRENT_USER, kRun, kName, RRF_RT_REG_SZ, nullptr, saved, &size) ==
             ERROR_SUCCESS &&
         saved == Command() && !TurnedOff();
}

bool SetOpensAtLogin(bool on) {
  ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kApproved, kName);
  if (!on) {
    const LSTATUS gone = ::RegDeleteKeyValueW(HKEY_CURRENT_USER, kRun, kName);
    return gone == ERROR_SUCCESS || gone == ERROR_FILE_NOT_FOUND;
  }
  const std::wstring command = Command();
  return ::RegSetKeyValueW(HKEY_CURRENT_USER, kRun, kName, REG_SZ, command.c_str(),
                           static_cast<DWORD>((command.size() + 1) * sizeof(wchar_t))) ==
         ERROR_SUCCESS;
}
