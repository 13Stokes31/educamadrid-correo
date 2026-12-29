#ifndef RUNNER_LOGIN_H_
#define RUNNER_LOGIN_H_

// Con esta orden Buzón se queda junto al reloj, sin enseñar la ventana. En Linux es la misma.
constexpr wchar_t kQuietOrder[] = L"--segundo-plano";

// Si Buzón se abre al iniciar sesión en Windows.
bool OpensAtLogin();
bool SetOpensAtLogin(bool on);

#endif  // RUNNER_LOGIN_H_
