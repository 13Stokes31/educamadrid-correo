#include "notices.h"

#include <objidl.h>
#include <roapi.h>
#include <windows.data.xml.dom.h>
#include <windows.ui.notifications.h>
#include <winstring.h>
#include <wrl/client.h>

#include <algorithm>
#include <atomic>
#include <utility>
#include <vector>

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

using Handler = ABI::Windows::Foundation::ITypedEventHandler<ToastNotification*, IInspectable*>;

// Se ha pulsado un aviso. Windows llama desde otro hilo: se le pasa a la ventana.
class Pressed : public Handler {
 public:
  Pressed(HWND window, std::string id) : window_(window), id_(std::move(id)) {}
  virtual ~Pressed() = default;

  HRESULT STDMETHODCALLTYPE QueryInterface(REFIID type, void** out) override {
    if (type == __uuidof(IUnknown) || type == __uuidof(IAgileObject) ||
        type == __uuidof(Handler)) {
      *out = static_cast<Handler*>(this);
      AddRef();
      return S_OK;
    }
    *out = nullptr;
    return E_NOINTERFACE;
  }
  ULONG STDMETHODCALLTYPE AddRef() override { return ++count_; }
  ULONG STDMETHODCALLTYPE Release() override {
    const ULONG left = --count_;
    if (left == 0) delete this;
    return left;
  }
  HRESULT STDMETHODCALLTYPE Invoke(IToastNotification*, IInspectable*) override {
    auto* id = new std::string(id_);
    if (!::PostMessageW(window_, kNoticeMessage, 0, reinterpret_cast<LPARAM>(id))) delete id;
    return S_OK;
  }

 private:
  std::atomic<ULONG> count_ = 1;
  const HWND window_;
  const std::string id_;
};

struct Notices {
  HWND window = nullptr;
  ComPtr<IToastNotificationManagerStatics> manager;
  ComPtr<IToastNotifier> notifier;
  // Mientras se puedan pulsar tienen que seguir aquí.
  std::vector<ComPtr<IToastNotification>> shown;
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
    } else if (c < 0x20 || c == 0xFFFE || c == 0xFFFF) {
      out += L' ';
    } else {
      out += c;
    }
  }
  return out;
}

void Register() {
  const std::wstring key = std::wstring(L"Software\\Classes\\AppUserModelId\\") + kApp;
  const std::wstring icon = ProgramFolder() + L"\\data\\buzon.png";
  auto put = [&key](const wchar_t* name, const std::wstring& value) {
    ::RegSetKeyValueW(HKEY_CURRENT_USER, key.c_str(), name, REG_SZ, value.c_str(),
                      static_cast<DWORD>((value.size() + 1) * sizeof(wchar_t)));
  };
  put(L"DisplayName", L"Buzón");
  put(L"IconUri", icon);
}

}  // namespace

bool NoticesReady(HWND window) {
  if (notices.notifier) return true;
  Register();
  notices.window = window;
  const Text name(RuntimeClass_Windows_UI_Notifications_ToastNotificationManager);
  if (FAILED(::RoGetActivationFactory(name.get(), IID_PPV_ARGS(&notices.manager)))) return false;
  if (FAILED(notices.manager->CreateToastNotifierWithId(Text(kApp).get(),
                                                        &notices.notifier))) {
    return false;
  }
  // Los de la última vez ya no llevarían a ningún mensaje.
  NoticesClear();
  return true;
}

bool NoticeShow(const std::string& id, const std::string& title, const std::string& body) {
  if (!notices.notifier) return false;
  std::wstring xml =
      L"<toast><visual><binding template=\"ToastGeneric\"><text>" +
      Escaped(Utf16FromUtf8(title)) + L"</text>";
  const std::wstring rest = Utf16FromUtf8(body);
  for (size_t from = 0; from < rest.size();) {
    const size_t end = std::min(rest.find(L'\n', from), rest.size());
    xml += L"<text>" + Escaped(rest.substr(from, end - from)) + L"</text>";
    from = end + 1;
  }
  xml += L"</binding></visual></toast>";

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
  ComPtr<Handler> pressed;
  pressed.Attach(new Pressed(notices.window, id));
  EventRegistrationToken token;
  toast->add_Activated(pressed.Get(), &token);
  if (FAILED(notices.notifier->Show(toast.Get()))) return false;
  notices.shown.push_back(toast);
  return true;
}

void NoticesClear() {
  notices.shown.clear();
  ComPtr<IToastNotificationManagerStatics2> more;
  ComPtr<IToastNotificationHistory> history;
  if (notices.manager && SUCCEEDED(notices.manager.As(&more)) &&
      SUCCEEDED(more->get_History(&history))) {
    history->ClearWithId(Text(kApp).get());
  }
}
