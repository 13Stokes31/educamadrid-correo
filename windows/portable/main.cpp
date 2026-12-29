// Buzón en un solo archivo. Lleva dentro, comprimido, lo mismo que pone el instalador. La
// primera vez lo deja en una carpeta del usuario, porque Flutter lo necesita suelto; después
// solo lo abre. Lo compila windows/instalador/preparar.ps1.
#include <windows.h>

#include <setupapi.h>
#include <shellapi.h>
#include <shlobj.h>

#include <cstdint>
#include <string>

namespace {

struct Payload {
  const uint8_t* data = nullptr;
  DWORD size = 0;
};

Payload Inside() {
  HRSRC found = ::FindResourceW(nullptr, MAKEINTRESOURCEW(1), RT_RCDATA);
  if (found == nullptr) return {};
  HGLOBAL loaded = ::LoadResource(nullptr, found);
  return {static_cast<const uint8_t*>(::LockResource(loaded)), ::SizeofResource(nullptr, found)};
}

// Cada versión va a su carpeta, con un nombre que sale de su contenido (FNV-1a).
std::wstring Mark(const Payload& payload) {
  uint64_t mark = 14695981039346656037ull;
  for (DWORD i = 0; i < payload.size; i++) mark = (mark ^ payload.data[i]) * 1099511628211ull;
  std::wstring text;
  for (int i = 0; i < 16; i++, mark >>= 4) text += L"0123456789abcdef"[mark & 15];
  return text;
}

bool Exists(const std::wstring& path) {
  return ::GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES;
}

void Erase(const std::wstring& folder) {
  const std::wstring list = folder + L'\0';
  SHFILEOPSTRUCTW work = {};
  work.wFunc = FO_DELETE;
  work.pFrom = list.c_str();
  work.fFlags = FOF_NO_UI;
  ::SHFileOperationW(&work);
}

UINT CALLBACK Unpack(PVOID context, UINT notice, UINT_PTR first, UINT_PTR) {
  if (notice == SPFILENOTIFY_FILEINCABINET) {
    auto* file = reinterpret_cast<FILE_IN_CABINET_INFO_W*>(first);
    const std::wstring target =
        *static_cast<const std::wstring*>(context) + L"\\" + file->NameInCabinet;
    ::SHCreateDirectoryExW(nullptr, target.substr(0, target.find_last_of(L'\\')).c_str(),
                           nullptr);
    if (target.size() >= MAX_PATH) return FILEOP_ABORT;
    ::lstrcpynW(file->FullTargetName, target.c_str(), MAX_PATH);
    return FILEOP_DOIT;
  }
  if (notice == SPFILENOTIFY_FILEEXTRACTED) {
    return reinterpret_cast<FILEPATHS_W*>(first)->Win32Error;
  }
  // Falta otro archivo comprimido: nunca pasa, va todo en uno.
  if (notice == SPFILENOTIFY_NEEDNEWCABINET) return ERROR_FILE_NOT_FOUND;
  return NO_ERROR;
}

// Se prepara aparte y se le pone el nombre al final: a medias no se usaría nunca.
bool Prepare(const Payload& payload, const std::wstring& folder) {
  const std::wstring work = folder + L"-" + std::to_wstring(::GetCurrentProcessId());
  const std::wstring cabinet = work + L".cab";
  if (::SHCreateDirectoryExW(nullptr, work.c_str(), nullptr) != ERROR_SUCCESS) return false;
  HANDLE file = ::CreateFileW(cabinet.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS,
                              FILE_ATTRIBUTE_NORMAL, nullptr);
  DWORD written = 0;
  bool done = file != INVALID_HANDLE_VALUE &&
              ::WriteFile(file, payload.data, payload.size, &written, nullptr) &&
              written == payload.size;
  if (file != INVALID_HANDLE_VALUE) ::CloseHandle(file);
  done = done && ::SetupIterateCabinetW(cabinet.c_str(), 0, Unpack,
                                        const_cast<std::wstring*>(&work));
  ::DeleteFileW(cabinet.c_str());
  done = done && ::MoveFileW(work.c_str(), folder.c_str());
  if (!done) Erase(work);
  return done || Exists(folder);
}

// Las versiones anteriores, menos la que siga abierta: su programa no se deja borrar.
void EraseOld(const std::wstring& root, const std::wstring& current) {
  WIN32_FIND_DATAW found;
  HANDLE search = ::FindFirstFileW((root + L"\\*").c_str(), &found);
  if (search == INVALID_HANDLE_VALUE) return;
  do {
    const std::wstring name = found.cFileName;
    const std::wstring folder = root + L"\\" + name;
    const std::wstring program = folder + L"\\buzon.exe";
    if (name == L"." || name == L".." || name == current || !Exists(program)) continue;
    if (::DeleteFileW(program.c_str())) Erase(folder);
  } while (::FindNextFileW(search, &found));
  ::FindClose(search);
}

int Fail(const std::wstring& text) {
  ::MessageBoxW(nullptr, text.c_str(), L"Buzón", MB_OK | MB_ICONERROR);
  return EXIT_FAILURE;
}

}  // namespace

int APIENTRY wWinMain(HINSTANCE, HINSTANCE, wchar_t* arguments, int) {
  wchar_t* local = nullptr;
  const Payload payload = Inside();
  if (payload.data == nullptr ||
      FAILED(::SHGetKnownFolderPath(FOLDERID_LocalAppData, 0, nullptr, &local))) {
    return Fail(L"El archivo de Buzón está incompleto. Descárgalo otra vez.");
  }
  const std::wstring root = std::wstring(local) + L"\\Buzon portable";
  ::CoTaskMemFree(local);
  const std::wstring mark = Mark(payload);
  const std::wstring folder = root + L"\\" + mark;
  const std::wstring program = folder + L"\\buzon.exe";
  if (!Exists(program) && !Prepare(payload, folder)) {
    return Fail(L"No se ha podido preparar Buzón en:\n" + folder +
                L"\n\nMira si queda sitio en el disco.");
  }
  EraseOld(root, mark);

  // Para que lo que se abra al iniciar sesión sea este archivo: windows/runner/login.cpp.
  wchar_t self[MAX_PATH * 4] = L"";
  if (::GetModuleFileNameW(nullptr, self, ARRAYSIZE(self)) < ARRAYSIZE(self)) {
    ::SetEnvironmentVariableW(L"BUZON_PORTABLE", self);
  }
  std::wstring command = L"\"" + program + L"\" " + arguments;
  STARTUPINFOW start = {};
  start.cb = sizeof(start);
  PROCESS_INFORMATION process = {};
  if (!::CreateProcessW(program.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
                        folder.c_str(), &start, &process)) {
    return Fail(L"Este equipo no deja abrir Buzón (error " + std::to_wstring(::GetLastError()) +
                L"). Puede que tenga bloqueados los programas que no ha instalado un "
                L"administrador.");
  }
  ::CloseHandle(process.hThread);
  ::CloseHandle(process.hProcess);
  return EXIT_SUCCESS;
}
