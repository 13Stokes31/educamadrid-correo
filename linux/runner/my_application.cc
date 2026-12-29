#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <glib/gstdio.h>

#include <cstring>

#include "flutter/generated_plugin_registrant.h"
#include "tray.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  // Con lib/tray.dart y con lib/notices.dart.
  FlMethodChannel* channel;
  FlMethodChannel* notices;
  // Lo ha abierto el escritorio al iniciar sesión, y la ventana aún no se ha enseñado.
  gboolean quiet;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Al iniciar sesión en el equipo no se enseña la ventana. Se sabe por la orden que pone Buzón
// o, si la entrada se ha puesto a mano, porque systemd apunta qué arranca el escritorio.
static gboolean opened_at_login(gchar** arguments) {
  if (g_strv_contains(arguments, "--segundo-plano")) return TRUE;
  g_autofree gchar* unit = nullptr;
  return g_file_get_contents("/proc/self/cgroup", &unit, nullptr, nullptr) &&
         strstr(unit, "/app-" APPLICATION_ID "@autostart.service") != nullptr;
}

static gchar* login_entry() {
  return g_build_filename(g_get_user_config_dir(), "autostart",
                          APPLICATION_ID ".desktop", nullptr);
}

static gboolean opens_at_login() {
  g_autofree gchar* path = login_entry();
  g_autoptr(GKeyFile) entry = g_key_file_new();
  return g_key_file_load_from_file(entry, path, G_KEY_FILE_NONE, nullptr) &&
         !g_key_file_get_boolean(entry, G_KEY_FILE_DESKTOP_GROUP,
                                 G_KEY_FILE_DESKTOP_KEY_HIDDEN, nullptr);
}

// La ruta va entre comillas, como pide la norma de los accesos: puede llevar espacios.
static gchar* login_command() {
  g_autofree gchar* program = g_file_read_link("/proc/self/exe", nullptr);
  GString* command = g_string_new("\"");
  for (const gchar* c = program ? program : "buzon"; *c != '\0'; c++) {
    if (strchr("\"`$\\", *c) != nullptr) g_string_append_c(command, '\\');
    if (*c == '%') g_string_append_c(command, '%');
    g_string_append_c(command, *c);
  }
  g_string_append(command, "\" --segundo-plano");
  return g_string_free(command, FALSE);
}

static void set_opens_at_login(gboolean on) {
  g_autofree gchar* path = login_entry();
  if (!on) {
    g_unlink(path);
    return;
  }
  g_autofree gchar* folder = g_path_get_dirname(path);
  g_mkdir_with_parents(folder, 0700);
  g_autofree gchar* command = login_command();
  g_autoptr(GKeyFile) entry = g_key_file_new();
  const gchar* const lines[][2] = {{G_KEY_FILE_DESKTOP_KEY_TYPE, "Application"},
                                   {G_KEY_FILE_DESKTOP_KEY_NAME, "Buzón"},
                                   {G_KEY_FILE_DESKTOP_KEY_ICON, APPLICATION_ID},
                                   {G_KEY_FILE_DESKTOP_KEY_EXEC, command}};
  for (const auto& line : lines) {
    g_key_file_set_string(entry, G_KEY_FILE_DESKTOP_GROUP, line[0], line[1]);
  }
  g_key_file_save_to_file(entry, path, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  if (self->quiet) return;
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// En Wayland, Flutter 3.50 dibuja en una superficie que se pierde al esconder la ventana, y
// no pide otra hasta que se recoloca su contenido. Sin esto la ventana vuelve en negro.
static void place_again(GtkWidget* widget, gpointer) {
  gtk_widget_queue_resize(widget);
  if (GTK_IS_CONTAINER(widget)) {
    gtk_container_forall(GTK_CONTAINER(widget), place_again, nullptr);
  }
}

// Vuelve a enseñar la ventana. `token` es el permiso del escritorio para ponerla delante.
static void show_window(gpointer data, const gchar* token) {
  GList* windows = gtk_application_get_windows(GTK_APPLICATION(data));
  if (windows == nullptr) return;
  tray_hide();
  MY_APPLICATION(data)->quiet = FALSE;
  GtkWindow* window = GTK_WINDOW(windows->data);
  gtk_widget_show(GTK_WIDGET(window));
  place_again(GTK_WIDGET(window), nullptr);
  if (token != nullptr) gtk_window_set_startup_id(window, token);
  gtk_window_present(window);
}

// «Salir»: Dart termina lo que tenga a medias y cierra la aplicación.
static void quit(gpointer data) {
  fl_method_channel_invoke_method(MY_APPLICATION(data)->channel, "salir",
                                  nullptr, nullptr, nullptr, nullptr);
}

// El número sobre el icono de la barra de ventanas. Es el protocolo de Unity, que Plasma
// también entiende. Solo sale si Buzón está en el menú de aplicaciones.
static void badge(GApplication* application, gint64 count) {
  GDBusConnection* bus = g_application_get_dbus_connection(application);
  if (bus == nullptr) return;
  GVariantBuilder values;
  g_variant_builder_init(&values, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&values, "{sv}", "count", g_variant_new_int64(count));
  g_variant_builder_add(&values, "{sv}", "count-visible",
                        g_variant_new_boolean(count > 0));
  g_dbus_connection_emit_signal(
      bus, nullptr, "/org/proyectocorreo/buzon", "com.canonical.Unity.LauncherEntry",
      "Update",
      g_variant_new("(sa{sv})", "application://" APPLICATION_ID ".desktop", &values),
      nullptr);
}

static void channel_cb(FlMethodChannel* channel, FlMethodCall* call,
                       gpointer data) {
  if (g_strcmp0(fl_method_call_get_name(call), "mostrar") == 0) {
    show_window(data, nullptr);
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  if (g_strcmp0(fl_method_call_get_name(call), "sinleer") == 0) {
    gint64 count = fl_value_get_int(fl_method_call_get_args(call));
    tray_unread(count);
    badge(G_APPLICATION(data), count);
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  if (g_strcmp0(fl_method_call_get_name(call), "callado") == 0) {
    g_autoptr(FlValue) quiet = fl_value_new_bool(MY_APPLICATION(data)->quiet);
    fl_method_call_respond_success(call, quiet, nullptr);
    return;
  }
  if (g_strcmp0(fl_method_call_get_name(call), "inicio") == 0) {
    g_autoptr(FlValue) on = fl_value_new_bool(opens_at_login());
    fl_method_call_respond_success(call, on, nullptr);
    return;
  }
  if (g_strcmp0(fl_method_call_get_name(call), "ponerinicio") == 0) {
    set_opens_at_login(fl_value_get_bool(fl_method_call_get_args(call)));
    fl_method_call_respond_success(call, nullptr, nullptr);
    return;
  }
  if (g_strcmp0(fl_method_call_get_name(call), "esconder") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  GList* windows = gtk_application_get_windows(GTK_APPLICATION(data));
  gboolean hidden = windows != nullptr && tray_show(show_window, quit, data);
  if (hidden) gtk_widget_hide(GTK_WIDGET(windows->data));
  g_autoptr(FlValue) result = fl_value_new_bool(hidden);
  fl_method_call_respond_success(call, result, nullptr);
}

// Se ha pulsado un aviso o uno de sus botones. La acción se llama como lo que se le pide a
// Dart, y solo «Eliminar» no enseña la ventana.
static void press_notice_cb(GSimpleAction* action, GVariant* id, gpointer data) {
  MyApplication* self = MY_APPLICATION(data);
  if (self->notices == nullptr) return;
  const gchar* name = g_action_get_name(G_ACTION(action));
  if (g_strcmp0(name, "eliminar") != 0) show_window(self, nullptr);
  g_autoptr(FlValue) value = fl_value_new_string(g_variant_get_string(id, nullptr));
  fl_method_channel_invoke_method(self->notices, name, value, nullptr,
                                  nullptr, nullptr);
}

static void notices_cb(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  GApplication* application = G_APPLICATION(data);
  const gchar* name = fl_method_call_get_name(call);
  FlValue* args = fl_method_call_get_args(call);
  if (g_strcmp0(name, "permiso") == 0) {
    g_autoptr(FlValue) result = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(call, result, nullptr);
    return;
  }
  if (g_strcmp0(name, "avisar") == 0) {
    const gchar* id = fl_value_get_string(fl_value_lookup_string(args, "id"));
    g_autoptr(GNotification) notice = g_notification_new(
        fl_value_get_string(fl_value_lookup_string(args, "title")));
    g_notification_set_body(
        notice, fl_value_get_string(fl_value_lookup_string(args, "body")));
    g_autofree gchar* program = g_file_read_link("/proc/self/exe", nullptr);
    g_autofree gchar* folder = g_path_get_dirname(program ? program : ".");
    g_autofree gchar* drawing =
        g_strdup_printf("%s/share/icons/hicolor/128x128/apps/%s.png", folder,
                        APPLICATION_ID);
    g_autoptr(GFile) file = g_file_new_for_path(drawing);
    g_autoptr(GIcon) icon = g_file_icon_new(file);
    g_notification_set_icon(notice, icon);
    g_notification_set_category(notice, "email.arrived");
    g_notification_set_default_action_and_target(notice, "app.abrir", "s", id);
    // Con varios mensajes a la vez no se sabría a cuál.
    if (fl_value_get_int(fl_value_lookup_string(args, "count")) == 1) {
      g_notification_add_button_with_target(notice, "Responder", "app.responder", "s", id);
      g_notification_add_button_with_target(notice, "Eliminar", "app.eliminar", "s", id);
    }
    g_application_send_notification(application, id, notice);
  } else if (g_strcmp0(name, "quitar") == 0) {
    for (size_t i = 0; i < fl_value_get_length(args); i++) {
      g_application_withdraw_notification(
          application, fl_value_get_string(fl_value_get_list_value(args, i)));
    }
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Buzón ya estaba abierto, quizá en segundo plano: se enseña esa ventana.
  if (self->channel != nullptr) {
    show_window(self, nullptr);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "Buzón");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));
  if (self->quiet) {
    // Sin ventana nadie le da su tamaño, y todo se colocaría en un solo punto.
    GtkAllocation size = {0, 0, 1280, 720};
    gtk_widget_get_preferred_size(GTK_WIDGET(view), nullptr, nullptr);
    gtk_widget_size_allocate(GTK_WIDGET(view), &size);
  }

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "buzon/ventana",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->channel, channel_cb, self,
                                            nullptr);
  self->notices = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "buzon/avisos",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->notices, notices_cb, self,
                                            nullptr);
  const GActionEntry presses[] = {{"abrir", press_notice_cb, "s"},
                                  {"responder", press_notice_cb, "s"},
                                  {"eliminar", press_notice_cb, "s"}};
  g_action_map_add_action_entries(G_ACTION_MAP(self), presses, G_N_ELEMENTS(presses),
                                  self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  self->quiet = opened_at_login(self->dart_entrypoint_arguments);
  if (self->quiet && g_application_get_is_remote(application)) {
    // Ya está abierto: el escritorio no tiene por qué ponerlo delante.
    *exit_status = 0;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Con el portal del escritorio, los diálogos de archivos son los suyos (en KDE, los de
// Dolphin) y no los de GTK. GTK solo lo usa si se le pide con esta variable. lib/attachments.dart
// también la mira: ese diálogo ya pregunta antes de reemplazar un archivo.
static void use_desktop_dialogs(GApplication* application) {
  GDBusConnection* bus = g_application_get_dbus_connection(application);
  if (bus == nullptr) return;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.DBus", "/org/freedesktop/DBus",
      "org.freedesktop.DBus", "ListActivatableNames", nullptr,
      G_VARIANT_TYPE("(as)"), G_DBUS_CALL_FLAGS_NONE, 1000, nullptr, nullptr);
  if (reply == nullptr) return;
  g_autofree const gchar** names = nullptr;
  g_variant_get(reply, "(^a&s)", &names);
  if (g_strv_contains(names, "org.freedesktop.portal.Desktop")) {
    g_setenv("GTK_USE_PORTAL", "1", FALSE);
  }
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  use_desktop_dialogs(application);

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.
  tray_hide();

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->channel);
  g_clear_object(&self->notices);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);
  // El nombre que llevan los avisos.
  g_set_application_name("Buzón");

  // Una sola a la vez: abrirla de nuevo enseña la que estaba en segundo plano. Sin opciones: su
  // nombre, G_APPLICATION_DEFAULT_FLAGS, no existe en GLib anterior a la 2.74.
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     static_cast<GApplicationFlags>(0), nullptr));
}
