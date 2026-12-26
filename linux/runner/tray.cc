#include "tray.h"

#include <gdk-pixbuf/gdk-pixbuf.h>
#include <unistd.h>

namespace {

constexpr char kWatcher[] = "org.kde.StatusNotifierWatcher";
constexpr char kWatcherPath[] = "/StatusNotifierWatcher";
constexpr char kItemPath[] = "/StatusNotifierItem";
constexpr char kMenuPath[] = "/MenuBar";
// Entradas del menú.
constexpr gint32 kOpen = 1, kQuit = 2;

constexpr char kXml[] = R"xml(<node>
  <interface name="org.kde.StatusNotifierItem">
    <property name="Category" type="s" access="read"/>
    <property name="Id" type="s" access="read"/>
    <property name="Title" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="IconName" type="s" access="read"/>
    <property name="IconPixmap" type="a(iiay)" access="read"/>
    <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
    <property name="ItemIsMenu" type="b" access="read"/>
    <property name="Menu" type="o" access="read"/>
    <method name="ProvideXdgActivationToken"><arg type="s" direction="in"/></method>
    <method name="Activate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
    <method name="SecondaryActivate"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
    <method name="ContextMenu"><arg type="i" direction="in"/><arg type="i" direction="in"/></method>
    <method name="Scroll"><arg type="i" direction="in"/><arg type="s" direction="in"/></method>
  </interface>
  <interface name="com.canonical.dbusmenu">
    <property name="Version" type="u" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="TextDirection" type="s" access="read"/>
    <property name="IconThemePath" type="as" access="read"/>
    <method name="GetLayout">
      <arg type="i" direction="in"/><arg type="i" direction="in"/><arg type="as" direction="in"/>
      <arg type="u" direction="out"/><arg type="(ia{sv}av)" direction="out"/>
    </method>
    <method name="GetGroupProperties">
      <arg type="ai" direction="in"/><arg type="as" direction="in"/>
      <arg type="a(ia{sv})" direction="out"/>
    </method>
    <method name="GetProperty">
      <arg type="i" direction="in"/><arg type="s" direction="in"/><arg type="v" direction="out"/>
    </method>
    <method name="Event">
      <arg type="i" direction="in"/><arg type="s" direction="in"/>
      <arg type="v" direction="in"/><arg type="u" direction="in"/>
    </method>
    <method name="EventGroup">
      <arg type="a(isvu)" direction="in"/><arg type="ai" direction="out"/>
    </method>
    <method name="AboutToShow"><arg type="i" direction="in"/><arg type="b" direction="out"/></method>
    <method name="AboutToShowGroup">
      <arg type="ai" direction="in"/><arg type="ai" direction="out"/><arg type="ai" direction="out"/>
    </method>
  </interface>
</node>)xml";

struct Tray {
  GDBusConnection* bus = nullptr;
  guint item = 0, menu = 0, owned = 0, watched = 0;
  gchar* name = nullptr;
  gchar* token = nullptr;
  TrayOpen open = nullptr;
  TrayQuit quit = nullptr;
  gpointer data = nullptr;
} tray;

const gchar* label(gint32 id) { return id == kOpen ? "Abrir Buzón" : "Salir"; }

// Propiedades de una entrada, o de la raíz del menú.
GVariant* properties(gint32 id) {
  GVariantBuilder b;
  g_variant_builder_init(&b, G_VARIANT_TYPE_VARDICT);
  if (id == 0) {
    g_variant_builder_add(&b, "{sv}", "children-display",
                          g_variant_new_string("submenu"));
  } else {
    g_variant_builder_add(&b, "{sv}", "label", g_variant_new_string(label(id)));
  }
  return g_variant_builder_end(&b);
}

GVariant* layout(gint32 id) {
  GVariantBuilder children;
  g_variant_builder_init(&children, G_VARIANT_TYPE("av"));
  if (id == 0) {
    g_variant_builder_add(&children, "v", layout(kOpen));
    g_variant_builder_add(&children, "v", layout(kQuit));
  }
  return g_variant_new("(i@a{sv}av)", id, properties(id), &children);
}

void open_window() {
  g_autofree gchar* token = g_steal_pointer(&tray.token);
  if (tray.open != nullptr) tray.open(tray.data, token);
}

void clicked(gint32 id, const gchar* event) {
  if (g_strcmp0(event, "clicked") != 0) return;
  if (id == kOpen) open_window();
  if (id == kQuit && tray.quit != nullptr) tray.quit(tray.data);
}

void item_call(GDBusConnection*, const gchar*, const gchar*, const gchar*,
               const gchar* method, GVariant* args, GDBusMethodInvocation* call,
               gpointer) {
  // Se contesta antes: al abrir la ventana el icono desaparece.
  g_autoptr(GVariant) kept = g_variant_ref(args);
  g_dbus_method_invocation_return_value(call, nullptr);
  if (g_strcmp0(method, "ProvideXdgActivationToken") == 0) {
    g_free(tray.token);
    g_variant_get(kept, "(s)", &tray.token);
  } else if (g_strcmp0(method, "Activate") == 0) {
    open_window();
  }
}

// Va el dibujo y no su nombre, porque el escritorio solo encuentra por el nombre los iconos
// de programas instalados. El protocolo pide cada píxel como opacidad, rojo, verde y azul.
GVariant* drawing() {
  GVariantBuilder all;
  g_variant_builder_init(&all, G_VARIANT_TYPE("a(iiay)"));
  const int sides[] = {22, 32, 48, 64};
  for (int side : sides) {
    g_autofree gchar* file = icon_file(side);
    g_autoptr(GdkPixbuf) image = gdk_pixbuf_new_from_file(file, nullptr);
    if (image == nullptr || !gdk_pixbuf_get_has_alpha(image)) continue;
    const guint8* pixels = gdk_pixbuf_read_pixels(image);
    int stride = gdk_pixbuf_get_rowstride(image);
    g_autoptr(GByteArray) argb = g_byte_array_new();
    for (int y = 0; y < side; y++) {
      for (int x = 0; x < side; x++) {
        const guint8* p = pixels + y * stride + x * 4;
        const guint8 one[] = {p[3], p[0], p[1], p[2]};
        g_byte_array_append(argb, one, sizeof(one));
      }
    }
    g_variant_builder_add(&all, "(ii@ay)", side, side,
                          g_variant_new_fixed_array(G_VARIANT_TYPE_BYTE,
                                                    argb->data, argb->len, 1));
  }
  return g_variant_builder_end(&all);
}

GVariant* item_get(GDBusConnection*, const gchar*, const gchar*, const gchar*,
                   const gchar* name, GError**, gpointer) {
  if (g_strcmp0(name, "Category") == 0) {
    return g_variant_new_string("Communications");
  }
  if (g_strcmp0(name, "Id") == 0) return g_variant_new_string(APPLICATION_ID);
  if (g_strcmp0(name, "Status") == 0) return g_variant_new_string("Active");
  if (g_strcmp0(name, "IconName") == 0) {
    // Solo si falta el dibujo: sin nada que pulsar no se podría volver a la ventana.
    g_autofree gchar* file = icon_file(22);
    gboolean drawn = g_file_test(file, G_FILE_TEST_EXISTS);
    return g_variant_new_string(drawn ? "" : "mail-unread");
  }
  if (g_strcmp0(name, "IconPixmap") == 0) return drawing();
  if (g_strcmp0(name, "ToolTip") == 0) {
    return g_variant_new("(sa(iiay)ss)", "", nullptr, "Buzón",
                         "Sigue abierto en segundo plano");
  }
  if (g_strcmp0(name, "ItemIsMenu") == 0) return g_variant_new_boolean(FALSE);
  if (g_strcmp0(name, "Menu") == 0) return g_variant_new_object_path(kMenuPath);
  return g_variant_new_string("Buzón");
}

void menu_call(GDBusConnection*, const gchar*, const gchar*, const gchar*,
               const gchar* method, GVariant* args, GDBusMethodInvocation* call,
               gpointer) {
  if (g_strcmp0(method, "GetLayout") == 0) {
    gint32 id;
    g_variant_get_child(args, 0, "i", &id);
    g_dbus_method_invocation_return_value(
        call, g_variant_new("(u@(ia{sv}av))", 1, layout(id)));
  } else if (g_strcmp0(method, "GetGroupProperties") == 0) {
    GVariantBuilder b;
    g_variant_builder_init(&b, G_VARIANT_TYPE("a(ia{sv})"));
    for (gint32 id = 0; id <= kQuit; id++) {
      g_variant_builder_add(&b, "(i@a{sv})", id, properties(id));
    }
    g_dbus_method_invocation_return_value(call,
                                          g_variant_new("(a(ia{sv}))", &b));
  } else if (g_strcmp0(method, "GetProperty") == 0) {
    gint32 id;
    g_variant_get_child(args, 0, "i", &id);
    g_dbus_method_invocation_return_value(
        call, g_variant_new("(v)", g_variant_new_string(label(id))));
  } else if (g_strcmp0(method, "Event") == 0) {
    gint32 id;
    g_autofree gchar* event = nullptr;
    g_variant_get_child(args, 0, "i", &id);
    g_variant_get_child(args, 1, "s", &event);
    g_dbus_method_invocation_return_value(call, nullptr);
    clicked(id, event);
  } else if (g_strcmp0(method, "EventGroup") == 0) {
    g_autoptr(GVariantIter) events = nullptr;
    g_variant_get(args, "(a(isvu))", &events);
    g_dbus_method_invocation_return_value(call,
                                          g_variant_new("(ai)", nullptr));
    gint32 id;
    gchar* event;
    while (g_variant_iter_next(events, "(isvu)", &id, &event, nullptr,
                               nullptr)) {
      clicked(id, event);
      g_free(event);
    }
  } else if (g_strcmp0(method, "AboutToShow") == 0) {
    g_dbus_method_invocation_return_value(call, g_variant_new("(b)", FALSE));
  } else {
    g_dbus_method_invocation_return_value(
        call, g_variant_new("(aiai)", nullptr, nullptr));
  }
}

GVariant* menu_get(GDBusConnection*, const gchar*, const gchar*, const gchar*,
                   const gchar* name, GError**, gpointer) {
  if (g_strcmp0(name, "Version") == 0) return g_variant_new_uint32(3);
  if (g_strcmp0(name, "Status") == 0) return g_variant_new_string("normal");
  if (g_strcmp0(name, "TextDirection") == 0) return g_variant_new_string("ltr");
  return g_variant_new_strv(nullptr, 0);
}

const GDBusInterfaceVTable kItem = {item_call, item_get, nullptr, {nullptr}};
const GDBusInterfaceVTable kMenu = {menu_call, menu_get, nullptr, {nullptr}};

void registered(GObject* bus, GAsyncResult* result, gpointer) {
  g_autoptr(GError) error = nullptr;
  g_autoptr(GVariant) reply =
      g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), result, &error);
  // Sin icono no habría forma de volver a la ventana.
  if (error != nullptr && tray.item != 0) open_window();
}

// Al empezar, y otra vez si el panel del escritorio se reinicia.
void watcher_appeared(GDBusConnection* bus, const gchar*, const gchar*,
                      gpointer) {
  g_dbus_connection_call(bus, kWatcher, kWatcherPath, kWatcher,
                         "RegisterStatusNotifierItem",
                         g_variant_new("(s)", tray.name), nullptr,
                         G_DBUS_CALL_FLAGS_NONE, -1, nullptr, registered,
                         nullptr);
}

void name_acquired(GDBusConnection* bus, const gchar*, gpointer) {
  if (tray.watched != 0) return;
  tray.watched = g_bus_watch_name_on_connection(
      bus, kWatcher, G_BUS_NAME_WATCHER_FLAGS_NONE, watcher_appeared, nullptr,
      nullptr, nullptr);
}

gboolean has_place(GDBusConnection* bus) {
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, kWatcher, kWatcherPath, "org.freedesktop.DBus.Properties", "Get",
      g_variant_new("(ss)", kWatcher, "IsStatusNotifierHostRegistered"),
      G_VARIANT_TYPE("(v)"), G_DBUS_CALL_FLAGS_NO_AUTO_START, 1000, nullptr,
      nullptr);
  if (reply == nullptr) return FALSE;
  g_autoptr(GVariant) value = nullptr;
  g_variant_get(reply, "(v)", &value);
  return g_variant_is_of_type(value, G_VARIANT_TYPE_BOOLEAN) &&
         g_variant_get_boolean(value);
}

}  // namespace

gchar* icon_file(int side) {
  g_autofree gchar* program = g_file_read_link("/proc/self/exe", nullptr);
  g_autofree gchar* folder = g_path_get_dirname(program ? program : ".");
  return g_strdup_printf("%s/share/icons/hicolor/%dx%d/apps/%s.png", folder,
                         side, side, APPLICATION_ID);
}

gboolean tray_show(TrayOpen open, TrayQuit quit, gpointer data) {
  if (tray.item != 0) return TRUE;
  g_autoptr(GDBusConnection) bus =
      g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr || !has_place(bus)) return FALSE;
  static GDBusNodeInfo* info = g_dbus_node_info_new_for_xml(kXml, nullptr);
  tray.bus = g_steal_pointer(&bus);
  tray.open = open;
  tray.quit = quit;
  tray.data = data;
  tray.name = g_strdup_printf("org.kde.StatusNotifierItem-%d-1", getpid());
  tray.item = g_dbus_connection_register_object(
      tray.bus, kItemPath, info->interfaces[0], &kItem, nullptr, nullptr,
      nullptr);
  tray.menu = g_dbus_connection_register_object(
      tray.bus, kMenuPath, info->interfaces[1], &kMenu, nullptr, nullptr,
      nullptr);
  if (tray.item == 0 || tray.menu == 0) {
    tray_hide();
    return FALSE;
  }
  tray.owned = g_bus_own_name_on_connection(tray.bus, tray.name,
                                            G_BUS_NAME_OWNER_FLAGS_NONE,
                                            name_acquired, nullptr, nullptr,
                                            nullptr);
  return TRUE;
}

void tray_hide() {
  if (tray.watched != 0) g_bus_unwatch_name(tray.watched);
  if (tray.owned != 0) g_bus_unown_name(tray.owned);
  if (tray.item != 0) g_dbus_connection_unregister_object(tray.bus, tray.item);
  if (tray.menu != 0) g_dbus_connection_unregister_object(tray.bus, tray.menu);
  g_clear_object(&tray.bus);
  g_free(tray.name);
  g_free(tray.token);
  tray = Tray();
}
