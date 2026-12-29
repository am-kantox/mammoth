#include "my_application.h"

#include <dlfcn.h>
#include <flutter_linux/flutter_linux.h>

#include "flutter/generated_plugin_registrant.h"

namespace {

constexpr const char* kDesktopTrayChannel = "com.oeditus.mammoth/desktop_tray";
constexpr int kAppIndicatorCategoryCommunications = 1;
constexpr int kAppIndicatorStatusActive = 1;

using AppIndicatorNewWithPathFn = GObject* (*)(const gchar* id,
                                               const gchar* icon_name,
                                               int category,
                                               const gchar* icon_theme_path);
using AppIndicatorSetStatusFn = void (*)(GObject* self, int status);
using AppIndicatorSetMenuFn = void (*)(GObject* self, GtkMenu* menu);
using AppIndicatorSetTitleFn = void (*)(GObject* self, const gchar* title);

}  // namespace

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  gboolean allow_quit;
  gboolean tray_active;
  GObject* indicator;
  GtkMenu* tray_menu;
  GtkStatusIcon* status_icon;
  FlMethodChannel* tray_channel;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void show_main_window(MyApplication* self) {
  if (self->window == nullptr) return;
  gtk_widget_show(GTK_WIDGET(self->window));
  gtk_window_deiconify(self->window);
  gtk_window_present(self->window);
}

static void quit_application(MyApplication* self) {
  self->allow_quit = TRUE;
  if (self->window != nullptr) {
    gtk_widget_destroy(GTK_WIDGET(self->window));
    self->window = nullptr;
  }
  g_application_quit(G_APPLICATION(self));
}

static void on_tray_show_activate(GtkMenuItem* /*item*/, gpointer user_data) {
  show_main_window(MY_APPLICATION(user_data));
}

static void on_tray_quit_activate(GtkMenuItem* /*item*/, gpointer user_data) {
  quit_application(MY_APPLICATION(user_data));
}

static gboolean on_window_delete_event(GtkWidget* widget,
                                       GdkEvent* /*event*/,
                                       gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (!self->allow_quit && self->tray_active) {
    gtk_widget_hide(widget);
    return TRUE;
  }
  return FALSE;
}

G_GNUC_BEGIN_IGNORE_DEPRECATIONS
static void on_status_icon_activate(GtkStatusIcon* /*icon*/,
                                    gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->window != nullptr && gtk_widget_get_visible(GTK_WIDGET(self->window))) {
    gtk_widget_hide(GTK_WIDGET(self->window));
  } else {
    show_main_window(self);
  }
}

static void on_status_icon_popup_menu(GtkStatusIcon* /*icon*/,
                                      guint /*button*/,
                                      guint /*activate_time*/,
                                      gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->tray_menu != nullptr) {
    gtk_menu_popup_at_pointer(self->tray_menu, nullptr);
  }
}
G_GNUC_END_IGNORE_DEPRECATIONS

static void setup_tray_icon(MyApplication* self, const gchar* icon_path) {
  GtkWidget* menu = gtk_menu_new();
  GtkWidget* show_item = gtk_menu_item_new_with_label("Show Mammoth");
  GtkWidget* separator = gtk_separator_menu_item_new();
  GtkWidget* quit_item = gtk_menu_item_new_with_label("Quit Mammoth");

  g_signal_connect(show_item, "activate", G_CALLBACK(on_tray_show_activate),
                   self);
  g_signal_connect(quit_item, "activate", G_CALLBACK(on_tray_quit_activate),
                   self);

  gtk_menu_shell_append(GTK_MENU_SHELL(menu), show_item);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), separator);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit_item);
  gtk_widget_show_all(menu);

  self->tray_menu = GTK_MENU(g_object_ref_sink(menu));

  void* handle = dlopen("libayatana-appindicator3.so.1", RTLD_LAZY);
  if (handle == nullptr) {
    handle = dlopen("libappindicator3.so.1", RTLD_LAZY);
  }

  if (handle != nullptr) {
    auto new_with_path = reinterpret_cast<AppIndicatorNewWithPathFn>(
        dlsym(handle, "app_indicator_new_with_path"));
    auto set_status = reinterpret_cast<AppIndicatorSetStatusFn>(
        dlsym(handle, "app_indicator_set_status"));
    auto set_menu = reinterpret_cast<AppIndicatorSetMenuFn>(
        dlsym(handle, "app_indicator_set_menu"));
    auto set_title = reinterpret_cast<AppIndicatorSetTitleFn>(
        dlsym(handle, "app_indicator_set_title"));

    if (new_with_path != nullptr && set_status != nullptr &&
        set_menu != nullptr) {
      g_autofree gchar* icon_dir =
          icon_path != nullptr ? g_path_get_dirname(icon_path) : nullptr;
      const gchar* icon_name =
          icon_dir != nullptr ? "logo" : "application-x-executable";
      GObject* indicator = new_with_path(
          APPLICATION_ID, icon_name, kAppIndicatorCategoryCommunications,
          icon_dir != nullptr ? icon_dir : "");
      if (indicator != nullptr) {
        if (set_title != nullptr) {
          set_title(indicator, "Mammoth");
        }
        set_menu(indicator, self->tray_menu);
        set_status(indicator, kAppIndicatorStatusActive);
        self->indicator = indicator;
        self->tray_active = TRUE;
        return;
      }
    }
  }

  // Fallback for desktop environments without libayatana-appindicator3.
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  GtkStatusIcon* icon =
      icon_path != nullptr ? gtk_status_icon_new_from_file(icon_path)
                           : gtk_status_icon_new_from_icon_name(
                                 "application-x-executable");
  if (icon != nullptr) {
    gtk_status_icon_set_tooltip_text(icon, "Mammoth");
    gtk_status_icon_set_visible(icon, TRUE);
    g_signal_connect(icon, "activate", G_CALLBACK(on_status_icon_activate),
                     self);
    g_signal_connect(icon, "popup-menu", G_CALLBACK(on_status_icon_popup_menu),
                     self);
    self->status_icon = icon;
    self->tray_active = TRUE;
  }
  G_GNUC_END_IGNORE_DEPRECATIONS
}

static void on_tray_method_call(FlMethodChannel* /*channel*/,
                                FlMethodCall* method_call,
                                gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);

  g_autoptr(FlMethodResponse) response = nullptr;
  if (g_strcmp0(method, "quit") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    fl_method_call_respond(method_call, response, nullptr);
    quit_application(self);
    return;
  } else if (g_strcmp0(method, "showWindow") == 0) {
    show_main_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }

  fl_method_call_respond(method_call, response, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  if (self->window != nullptr) {
    show_main_window(self);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  gtk_window_set_title(window, "Mammoth");

  g_autofree gchar* resolved_icon_path = nullptr;
  g_autofree gchar* exe_path = g_file_read_link("/proc/self/exe", nullptr);
  if (exe_path != nullptr) {
    g_autofree gchar* exe_dir = g_path_get_dirname(exe_path);
    g_autofree gchar* icon_path =
        g_build_filename(exe_dir, "data", "flutter_assets", "stuff", "logo.png",
                         nullptr);
    if (g_file_test(icon_path, G_FILE_TEST_EXISTS)) {
      gtk_window_set_icon_from_file(window, icon_path, nullptr);
      resolved_icon_path = g_strdup(icon_path);
    }
  }

  setup_tray_icon(self, resolved_icon_path);
  g_signal_connect(window, "delete-event", G_CALLBACK(on_window_delete_event),
                   self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#121316");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->tray_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      kDesktopTrayChannel, FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->tray_channel, on_tray_method_call, self, nullptr);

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

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_object(&self->tray_channel);
  g_clear_object(&self->indicator);
  g_clear_object(&self->status_icon);
  g_clear_object(&self->tray_menu);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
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

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
