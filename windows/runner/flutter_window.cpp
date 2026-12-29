#include "flutter_window.h"

#include <flutter/standard_method_codec.h>
#include <shellapi.h>

#include <optional>
#include <string>
#include <string_view>
#include <utility>

#include "flutter/generated_plugin_registrant.h"
#include "login.h"
#include "notices.h"
#include "tray.h"
#include "utils.h"

namespace {

// Un dato de los que manda Dart.
template <typename T>
const T* Find(const flutter::EncodableValue* arguments, const char* name) {
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (map == nullptr) return nullptr;
  const auto found = map->find(flutter::EncodableValue(name));
  return found == map->end() ? nullptr : std::get_if<T>(&found->second);
}
std::string Field(const flutter::EncodableValue* arguments, const char* name) {
  const auto* text = Find<std::string>(arguments, name);
  return text == nullptr ? "" : *text;
}
int32_t Number(const flutter::EncodableValue* arguments, const char* name) {
  const auto* number = Find<int32_t>(arguments, name);
  return number == nullptr ? 0 : *number;
}

// Abre algo con el programa predeterminado. Da más de 32 si ha podido.
bool Open(HWND window, const std::wstring& what) {
  return reinterpret_cast<INT_PTR>(::ShellExecuteW(window, L"open", what.c_str(), nullptr,
                                                   nullptr, SW_SHOWNORMAL)) > 32;
}

}  // namespace

UINT ShowYourself() {
  static const UINT message = ::RegisterWindowMessageW(L"org.proyectocorreo.buzon.mostrar");
  return message;
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project, bool quiet)
    : project_(project), quiet_(quiet) {}

FlutterWindow::~FlutterWindow() { TrayHide(); }

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  // Escondida no toma el teclado: Windows la daría ya por activa, no avisaría al enseñarla, y
  // Flutter la creería delante, donde no se avisa del correo.
  SetChildContent(flutter_controller_->view()->GetNativeWindow(), !quiet_);

  auto channel = [this](const char* name, void (FlutterWindow::*act)(const Call&, Result)) {
    auto made = std::make_unique<Channel>(flutter_controller_->engine()->messenger(), name,
                                          &flutter::StandardMethodCodec::GetInstance());
    made->SetMethodCallHandler([this, act](const Call& call, Result result) {
      (this->*act)(call, std::move(result));
    });
    return made;
  };
  window_ = channel("buzon/ventana", &FlutterWindow::OnWindowCall);
  notices_ = channel("buzon/avisos", &FlutterWindow::OnNoticesCall);
  files_ = channel("buzon/adjuntos", &FlutterWindow::OnFilesCall);

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (!quiet_) this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::Reveal() {
  TrayHide();
  quiet_ = false;
  HWND window = GetHandle();
  ::ShowWindow(window, ::IsIconic(window) ? SW_RESTORE : SW_SHOW);
  ::SetForegroundWindow(window);
  if (flutter_controller_) {
    ::SetFocus(flutter_controller_->view()->GetNativeWindow());
    flutter_controller_->ForceRedraw();
  }
}

// Lo que haría Flutter, que solo pregunta si no ve otra ventana en el programa. Cuenta también
// las escondidas que crean los diálogos y las bibliotecas de Windows, y entonces cierra sin
// más: se perdería lo que se esté escribiendo.
void FlutterWindow::AskToClose() {
  static constexpr std::string_view kQuestion =
      R"({"method":"System.requestAppExit","args":{"type":"cancelable"}})";
  flutter_controller_->engine()->messenger()->Send(
      "flutter/platform", reinterpret_cast<const uint8_t*>(kQuestion.data()), kQuestion.size(),
      [this](const uint8_t* reply, size_t size) {
        const std::string_view answer(reinterpret_cast<const char*>(reply), size);
        if (answer.find("cancel") != std::string_view::npos) return;
        // No se puede cerrar desde aquí, dentro de Flutter.
        closing_ = true;
        ::PostMessageW(GetHandle(), WM_CLOSE, 0, 0);
      });
}

void FlutterWindow::Quit() {
  if (window_) window_->InvokeMethod("salir", nullptr);
}

void FlutterWindow::OnWindowCall(const Call& call, Result result) {
  if (call.method_name() == "mostrar") {
    Reveal();
    result->Success();
  } else if (call.method_name() == "sinleer") {
    TrayUnread(call.arguments()->LongValue());
    result->Success();
  } else if (call.method_name() == "esconder") {
    const bool hidden = TrayShow(GetHandle());
    if (hidden) ::ShowWindow(GetHandle(), SW_HIDE);
    result->Success(flutter::EncodableValue(hidden));
  } else if (call.method_name() == "callado") {
    result->Success(flutter::EncodableValue(quiet_));
  } else if (call.method_name() == "inicio") {
    result->Success(flutter::EncodableValue(OpensAtLogin()));
  } else if (call.method_name() == "ponerinicio") {
    const auto* on = std::get_if<bool>(call.arguments());
    SetOpensAtLogin(on != nullptr && *on);
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::OnNoticesCall(const Call& call, Result result) {
  if (call.method_name() == "permiso") {
    if (NoticesReady(GetHandle())) {
      result->Success(flutter::EncodableValue(true));
    } else {
      result->Error("avisos");
    }
  } else if (call.method_name() == "avisar") {
    const auto* data = call.arguments();
    // Con varios mensajes a la vez no se sabría a cuál responder.
    const bool buttons = Number(data, "count") == 1;
    if (NoticeShow(Field(data, "id"), Field(data, "title"), Field(data, "body"), buttons)) {
      result->Success();
    } else {
      result->Error("avisos");
    }
  } else if (call.method_name() == "quitar") {
    NoticesClear();
    result->Success();
  } else {
    result->NotImplemented();
  }
}

void FlutterWindow::OnFilesCall(const Call& call, Result result) {
  std::wstring what;
  if (call.method_name() == "enlace") {
    what = Utf16FromUtf8(Field(call.arguments(), "url"));
    // Cualquier otra cosa podría poner en marcha un programa.
    if (what.rfind(L"https://", 0) != 0 && what.rfind(L"http://", 0) != 0) what.clear();
  } else if (call.method_name() == "abrir") {
    // Dart ya ha comprobado que es un documento.
    what = Utf16FromUtf8(Field(call.arguments(), "path"));
  } else {
    result->NotImplemented();
    return;
  }
  if (!what.empty() && Open(GetHandle(), what)) {
    result->Success();
  } else {
    result->Error("abrir");
  }
}

void FlutterWindow::OnDestroy() {
  TrayHide();
  window_.reset();
  notices_.reset();
  files_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_CLOSE && flutter_controller_) {
    if (closing_) return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
    AskToClose();
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  if (message == ShowYourself()) {
    Reveal();
    return 0;
  }
  switch (TrayHandle(hwnd, message, wparam, lparam)) {
    case TrayAct::kOpen:
      Reveal();
      break;
    case TrayAct::kQuit:
      Quit();
      break;
    case TrayAct::kNone:
      break;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case kNoticeMessage: {
      const std::unique_ptr<NoticePress> press(reinterpret_cast<NoticePress*>(lparam));
      if (press->what != "eliminar") Reveal();
      if (notices_) {
        notices_->InvokeMethod(press->what,
                               std::make_unique<flutter::EncodableValue>(press->id));
      }
      return 0;
    }
    case WM_ENDSESSION:
      // Se apaga el equipo, o el instalador quiere poner otra versión: cerrar la ventana solo
      // la escondería.
      if (wparam) Quit();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
