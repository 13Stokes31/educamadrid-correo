#include "tray.h"

#include <objidl.h>
#include <shellapi.h>
#include <strsafe.h>
#include <windowsx.h>

#include <algorithm>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <string>

// GDI+ necesita estas dos, que NOMINMAX quita, y no compila limpio con todos los avisos.
namespace Gdiplus {
using std::max;
using std::min;
}  // namespace Gdiplus
#pragma warning(push)
#pragma warning(disable : 4458)
#include <gdiplus.h>
#pragma warning(pop)

#include "resource.h"
#include "utils.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kOpen = 1, kQuit = 2;
// Los dibujos van en una cuadrícula de 22 x 22.
constexpr float kGrid = 22;

struct Tray {
  HWND window = nullptr;
  HICON icon = nullptr;
} tray;

// Fuera de `tray` porque dura aunque el icono no esté.
int64_t unread = 0;

// El explorador lo manda al arrancar, también si se reinicia: hay que volver a ponerlo.
UINT PanelStarted() {
  static const UINT message = ::RegisterWindowMessageW(L"TaskbarCreated");
  return message;
}

bool PanelIsLight() {
  DWORD light = 0, size = sizeof(light);
  ::RegGetValueW(HKEY_CURRENT_USER,
                 L"Software\\Microsoft\\Windows\\CurrentVersion\\Themes\\Personalize",
                 L"SystemUsesLightTheme", RRF_RT_REG_DWORD, nullptr, &light, &size);
  return light != 0;
}

// El trazo del SVG del número de mensajes. El último, el 100, pone «99+».
std::string Drawing() {
  const int number = static_cast<int>(std::clamp<int64_t>(unread, 0, 100));
  const std::wstring name = ProgramFolder() + L"\\data\\bandeja\\icons\\buzon-panel-" +
                            std::to_wstring(number) + L".svg";
  FILE* file = nullptr;
  if (_wfopen_s(&file, name.c_str(), L"rb") != 0 || file == nullptr) return "";
  std::string svg;
  char part[4096];
  for (size_t read; (read = fread(part, 1, sizeof(part), file)) > 0;) {
    svg.append(part, read);
  }
  fclose(file);
  const size_t start = svg.find(" d=\"");
  if (start == std::string::npos) return "";
  return svg.substr(start + 4, svg.find('"', start + 4) - start - 4);
}

// Pasa el trazo a GDI+. Solo entiende lo que escribe bandeja.py: coordenadas absolutas.
bool Trace(const std::string& drawing, Gdiplus::GraphicsPath* path) {
  const char* at = drawing.c_str();
  char command = 0;
  Gdiplus::PointF now, first;
  auto number = [&at] {
    char* end = nullptr;
    const float value = strtof(at, &end);
    at = end;
    while (*at == ' ' || *at == ',') at++;
    return value;
  };
  auto point = [&number] {
    const float x = number();
    return Gdiplus::PointF(x, number());
  };
  while (*at != 0) {
    const char* before = at;
    if (::strchr("MLHVQCZ", *at) != nullptr) command = *at++;
    Gdiplus::PointF next = now;
    switch (command) {
      case 'M':
        path->StartFigure();
        now = first = point();
        command = 'L';
        continue;
      case 'Z':
        path->CloseFigure();
        now = first;
        continue;
      case 'H':
        next.X = number();
        path->AddLine(now, next);
        break;
      case 'V':
        next.Y = number();
        path->AddLine(now, next);
        break;
      case 'L':
        next = point();
        path->AddLine(now, next);
        break;
      case 'Q': {
        const Gdiplus::PointF pull = point();
        next = point();
        path->AddBezier(now,
                        {now.X + (pull.X - now.X) * 2 / 3, now.Y + (pull.Y - now.Y) * 2 / 3},
                        {next.X + (pull.X - next.X) * 2 / 3, next.Y + (pull.Y - next.Y) * 2 / 3},
                        next);
        break;
      }
      case 'C': {
        const Gdiplus::PointF one = point();
        const Gdiplus::PointF two = point();
        next = point();
        path->AddBezier(now, one, two, next);
        break;
      }
      default:
        return false;
    }
    now = next;
    if (at == before) return false;
  }
  return path->GetPointCount() > 0;
}

// Con el color de los demás iconos del panel, que puede ser claro u oscuro.
HICON Draw() {
  static ULONG_PTR started = 0;
  if (started == 0) {
    Gdiplus::GdiplusStartupInput input;
    if (Gdiplus::GdiplusStartup(&started, &input, nullptr) != Gdiplus::Ok) return nullptr;
  }
  Gdiplus::GraphicsPath path(Gdiplus::FillModeWinding);
  if (!Trace(Drawing(), &path)) return nullptr;
  const int side = ::GetSystemMetricsForDpi(SM_CXSMICON, ::GetDpiForSystem());
  Gdiplus::Bitmap bitmap(side, side, PixelFormat32bppARGB);
  Gdiplus::Graphics canvas(&bitmap);
  canvas.SetSmoothingMode(Gdiplus::SmoothingModeAntiAlias8x8);
  canvas.SetPixelOffsetMode(Gdiplus::PixelOffsetModeHalf);
  canvas.ScaleTransform(side / kGrid, side / kGrid);
  const Gdiplus::SolidBrush ink(PanelIsLight() ? Gdiplus::Color(27, 27, 27)
                                               : Gdiplus::Color(255, 255, 255));
  canvas.FillPath(&ink, &path);
  HICON icon = nullptr;
  bitmap.GetHICON(&icon);
  return icon;
}

NOTIFYICONDATAW Data() {
  NOTIFYICONDATAW data = {};
  data.cbSize = sizeof(data);
  data.hWnd = tray.window;
  data.uID = 1;
  return data;
}

// `action` es NIM_ADD o NIM_MODIFY.
bool Put(DWORD action) {
  HICON old = tray.icon;
  tray.icon = Draw();
  NOTIFYICONDATAW data = Data();
  data.uFlags = NIF_MESSAGE | NIF_ICON | NIF_TIP | NIF_SHOWTIP;
  data.uCallbackMessage = kTrayMessage;
  // Si falta el dibujo, el icono de Buzón: algo tiene que haber.
  data.hIcon = tray.icon != nullptr
                   ? tray.icon
                   : ::LoadIconW(::GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  const std::wstring tip =
      unread == 0   ? L"Buzón sigue abierto en segundo plano"
      : unread == 1 ? L"Buzón · Un mensaje sin leer"
                    : L"Buzón · " + std::to_wstring(unread) + L" mensajes sin leer";
  ::StringCchCopyW(data.szTip, ARRAYSIZE(data.szTip), tip.c_str());
  const bool done = ::Shell_NotifyIconW(action, &data) != FALSE;
  if (old != nullptr) ::DestroyIcon(old);
  if (done && action == NIM_ADD) {
    data.uVersion = NOTIFYICON_VERSION_4;
    ::Shell_NotifyIconW(NIM_SETVERSION, &data);
  }
  return done;
}

TrayAct Menu(HWND window, int x, int y) {
  HMENU menu = ::CreatePopupMenu();
  ::AppendMenuW(menu, MF_STRING, kOpen, L"Abrir Buzón");
  ::AppendMenuW(menu, MF_STRING, kQuit, L"Salir");
  ::SetMenuDefaultItem(menu, kOpen, FALSE);
  // Sin esto, el menú no se cierra al pulsar fuera de él.
  ::SetForegroundWindow(window);
  const UINT chosen = static_cast<UINT>(::TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, x, y, 0, window, nullptr));
  ::PostMessageW(window, WM_NULL, 0, 0);
  ::DestroyMenu(menu);
  return chosen == kOpen   ? TrayAct::kOpen
         : chosen == kQuit ? TrayAct::kQuit
                           : TrayAct::kNone;
}

}  // namespace

bool TrayShow(HWND window) {
  if (tray.window != nullptr) return true;
  PanelStarted();
  tray.window = window;
  if (Put(NIM_ADD)) return true;
  TrayHide();
  return false;
}

void TrayHide() {
  if (tray.window == nullptr) return;
  NOTIFYICONDATAW data = Data();
  ::Shell_NotifyIconW(NIM_DELETE, &data);
  if (tray.icon != nullptr) ::DestroyIcon(tray.icon);
  tray = Tray();
}

void TrayUnread(int64_t count) {
  if (count == unread) return;
  unread = count;
  if (tray.window != nullptr) Put(NIM_MODIFY);
}

TrayAct TrayHandle(HWND window, UINT message, WPARAM wparam, LPARAM lparam) {
  if (tray.window == nullptr) return TrayAct::kNone;
  if (message == PanelStarted()) {
    Put(NIM_ADD);
  } else if (message == WM_SETTINGCHANGE && lparam != 0 &&
             ::lstrcmpW(reinterpret_cast<const wchar_t*>(lparam), L"ImmersiveColorSet") == 0) {
    Put(NIM_MODIFY);
  } else if (message == kTrayMessage) {
    switch (LOWORD(lparam)) {
      case NIN_SELECT:
      case NIN_KEYSELECT:
        return TrayAct::kOpen;
      case WM_CONTEXTMENU:
        return Menu(window, GET_X_LPARAM(wparam), GET_Y_LPARAM(wparam));
    }
  }
  return TrayAct::kNone;
}
