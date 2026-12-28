#include "notices.h"

#include <notificationactivationcallback.h>
#include <objidl.h>
#include <roapi.h>
#include <windows.data.xml.dom.h>
#include <windows.ui.notifications.h>
#include <winstring.h>
#include <wrl/client.h>

#include <algorithm>

#include "utils.h"

namespace {

using Microsoft::WRL::ComPtr;
using namespace ABI::Windows::Data::Xml::Dom;
using namespace ABI::Windows::UI::Notifications;

// Windows reconoce a quien avisa por este nombre, que se apunta en el registro del usuario.
// Al desinstalar se borra: windows/instalador/buzon.iss.
constexpr wchar_t kApp[] = L"org.proyectocorreo.buzon";

class Text {
 public:
  explicit Text(const std::wstring& text) {
    ::WindowsCreateString(text.c_str(), static_cast<UINT32>(text.size()), &text_);
  }
  ~Text() { ::WindowsDeleteString(text_); }
  Text(const Text&) = delete;
  Text& operator=(const Text&) = delete;
  HSTRING get() const { return text_; }

 private:
  HSTRING text_ = nullptr;
};

// Con este número pide Windows que se le diga a Buzón qué se ha pulsado.
constexpr CLSID kActivator = {
    0x8b8bb53c, 0x581f, 0x4e97, {0xa3, 0x16, 0x67, 0x48, 0x36, 0x0c, 0x5d, 0xab}};
constexpr wchar_t kActivatorText[] = L"{8B8BB53C-581F-4E97-A316-6748360C5DAB}";

// Se ha pulsado un aviso o uno de sus botones. Por esta vía, y no por el aviso mismo, Windows
// deja que la ventana se ponga delante, y abre Buzón si estaba cerrado. Primero pide la clase
// y después un objeto suyo: basta uno que haga las dos cosas y dure lo que el programa.
class Activator final : public IClassFactory, public INotificationActivationCallback {
 public:
  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID type, void** out) override {
    if (type == __uuidof(IUnknown) || type == __uuidof(IClassFactory)) {
      *out = static_cast<IClassFactory*>(this);
    } else if (type == __uuidof(INotificationActivationCallback)) {
      *out = static_cast<INotificationActivationCallback*>(this);
    } else {
      *out = nullptr;
      return E_NOINTERFACE;
    }
    return S_OK;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return 2; }
  ULONG STDMETHODCALLTYPE Release() override { return 1; }
  HRESULT STDMETHODCALLTYPE CreateInstance(IUnknown* outer, REFIID type, void** out) override {
    if (outer != nullptr) return CLASS_E_NOAGGREGATION;
    return QueryInterface(type, out);
  }
  HRESULT STDMETHODCALLTYPE LockServer(BOOL) override { return S_OK; }

  // `pushed`: qué se le pide a Dart y de qué mensaje, como lo escribe `Order`.
  HRESULT STDMETHODCALLTYPE Activate(LPCWSTR, LPCWSTR pushed, const NOTIFICATION_USER_INPUT_DATA*,
                                     ULONG) override {
    const std::string order = Utf8FromUtf16(pushed);
    const size_t space = order.find(' ');
    if (space == std::string::npos) return S_OK;
    auto* press = new NoticePress{order.substr(0, space), order.substr(space + 1)};
    if (!::PostMessageW(window, kNoticeMessage, 0, reinterpret_cast<LPARAM>(press))) {
      delete press;
    }
    return S_OK;
  }

  HWND window = nullptr;
} activator;

struct Notices {
  ComPtr<IToastNotificationManagerStatics> manager;
  ComPtr<IToastNotifier> notifier;
} notices;

// El texto lo escribe quien manda el correo: no puede cambiar el aviso ni estropearlo.
std::wstring Escaped(const std::wstring& text) {
  std::wstring out;
  for (const wchar_t c : text) {
    if (c == L'&') {
      out += L"&amp;";
    } else if (c == L'<') {
      out += L"&lt;";
    } else if (c == L'>') {
      out += L"&gt;";
    } else if (c == L'"') {
      out += L"&quot;";
    } else if (c < 0x20 || c == 0xFFFE || c == 0xFFFF) {
      out += L' ';
    } else {
      out += c;
    }
  }
  return out;
}

// Lo que tiene que decir Windows al pulsar algo.
std::wstring Order(const wchar_t* what, const std::string& id) {
  return L"\"" + Escaped(std::wstring(what) + L" " + Utf16FromUtf8(id)) + L"\"";
}

void Put(const std::wstring& key, const wchar_t* name, const std::wstring& value) {
  ::RegSetKeyValueW(HKEY_CURRENT_USER, (L"Software\\Classes\\" + key).c_str(), name, REG_SZ,
                    value.c_str(), static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
}

void Register() {
  const std::wstring app = std::wstring(L"AppUserModelId\\") + kApp;
  Put(app, L"DisplayName", L"Buzón");
  Put(app, L"IconUri", ProgramFolder() + L"\\data\\buzon.png");
  Put(app, L"CustomActivator", kActivatorText);
  Put(std::wstring(L"CLSID\\") + kActivatorText + L"\\LocalServer32", nullptr,
      L"\"" + ProgramFolder() + L"\\buzon.exe\"");
}

}  // namespace

bool NoticesReady(HWND window) {
  if (notices.notifier) return true;
  Register();
  const Text name(RuntimeClass_Windows_UI_Notifications_ToastNotificationManager);
  if (FAILED(::RoGetActivationFactory(name.get(), IID_PPV_ARGS(&notices.manager)))) return false;
  if (FAILED(notices.manager->CreateToastNotifierWithId(Text(kApp).get(),
                                                        &notices.notifier))) {
    return false;
  }
  // Al abrir Buzón ya se ve lo que decían los de la última vez.
  NoticesClear();
  activator.window = window;
  DWORD kept = 0;
  ::CoRegisterClassObject(kActivator, static_cast<IClassFactory*>(&activator),
                          CLSCTX_LOCAL_SERVER, REGCLS_MULTIPLEUSE, &kept);
  return true;
}

bool NoticeShow(const std::string& id, const std::string& title, const std::string& body,
                bool buttons) {
  if (!notices.notifier) return false;
  std::wstring xml =
      L"<toast launch=" + Order(L"abrir", id) +
      L"><visual><binding template=\"ToastGeneric\"><text>" +
      Escaped(Utf16FromUtf8(title)) + L"</text>";
  const std::wstring rest = Utf16FromUtf8(body);
  for (size_t from = 0; from < rest.size();) {
    const size_t end = std::min(rest.find(L'\n', from), rest.size());
    xml += L"<text>" + Escaped(rest.substr(from, end - from)) + L"</text>";
    from = end + 1;
  }
  xml += L"</binding></visual>";
  if (buttons) {
    xml += L"<actions><action content=\"Responder\" arguments=" + Order(L"responder", id) +
           L"/><action content=\"Eliminar\" activationType=\"background\" arguments=" +
           Order(L"eliminar", id) + L"/></actions>";
  }
  xml += L"</toast>";

  ComPtr<IInspectable> made;
  ComPtr<IXmlDocumentIO> loader;
  ComPtr<IXmlDocument> document;
  ComPtr<IToastNotificationFactory> factory;
  ComPtr<IToastNotification> toast;
  if (FAILED(::RoActivateInstance(Text(RuntimeClass_Windows_Data_Xml_Dom_XmlDocument).get(),
                                  &made)) ||
      FAILED(made.As(&loader)) || FAILED(loader->LoadXml(Text(xml).get())) ||
      FAILED(made.As(&document)) ||
      FAILED(::RoGetActivationFactory(
          Text(RuntimeClass_Windows_UI_Notifications_ToastNotification).get(),
          IID_PPV_ARGS(&factory))) ||
      FAILED(factory->CreateToastNotification(document.Get(), &toast))) {
    return false;
  }
  return SUCCEEDED(notices.notifier->Show(toast.Get()));
}

void NoticesClear() {
  ComPtr<IToastNotificationManagerStatics2> more;
  ComPtr<IToastNotificationHistory> history;
  if (notices.manager && SUCCEEDED(notices.manager.As(&more)) &&
      SUCCEEDED(more->get_History(&history))) {
    history->ClearWithId(Text(kApp).get());
  }
}
