#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// El mensaje con el que otra apertura de Buzón pide a esta que se enseñe (main.cpp).
UINT ShowYourself();

// La ventana de Buzón: enseña la interfaz y hace lo que esta le pide a Windows.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|. Con |quiet| no se
  // enseña hasta que lo pida Dart o quien usa Buzón.
  FlutterWindow(const flutter::DartProject& project, bool quiet);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  using Channel = flutter::MethodChannel<flutter::EncodableValue>;
  using Call = flutter::MethodCall<flutter::EncodableValue>;
  using Result = std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>;

  // Vuelve a enseñar la ventana y la pone delante.
  void Reveal();
  // Pregunta a Dart si se puede cerrar.
  void AskToClose();
  // «Salir»: Dart termina lo que tenga a medias y cierra la aplicación.
  void Quit();

  void OnWindowCall(const Call& call, Result result);
  void OnNoticesCall(const Call& call, Result result);
  void OnFilesCall(const Call& call, Result result);

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Con lib/tray.dart, lib/notices.dart y lib/attachments.dart.
  std::unique_ptr<Channel> window_, notices_, files_;

  // Dart ya ha dicho que sí.
  bool closing_ = false;
  // Se ha abierto al iniciar sesión, y la ventana aún no se ha enseñado.
  bool quiet_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
