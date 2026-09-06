#include "my_application.h"

#include <flutter_linux/flutter_linux.h>
#include <malloc.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlMethodChannel* window_channel;
  guint hide_timeout_id;
  gboolean hide_pending;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void quit_action_cb(GSimpleAction*, GVariant*, gpointer user_data) {
  g_application_quit(G_APPLICATION(user_data));
}

static const GActionEntry app_actions[] = {
    {"quit", quit_action_cb, nullptr, nullptr, nullptr},
};

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  GtkWidget* window = gtk_widget_get_toplevel(GTK_WIDGET(view));
  gtk_widget_show(window);
  gtk_window_present(GTK_WINDOW(window));
}

// Keep the process alive so global launchers can present the existing window
// and clipboard contents remain available after the close button is pressed.
static gboolean trim_memory_cb(gpointer) {
  malloc_trim(0);
  return G_SOURCE_REMOVE;
}

static void finish_hiding(MyApplication* self) {
  if (!self->hide_pending) {
    return;
  }
  self->hide_pending = FALSE;
  gtk_widget_hide(GTK_WIDGET(self->window));
  g_timeout_add(750, trim_memory_cb, nullptr);
}

static gboolean hide_timeout_cb(gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  self->hide_timeout_id = 0;
  finish_hiding(self);
  return G_SOURCE_REMOVE;
}

static void prepare_hide_response_cb(GObject* object, GAsyncResult* result,
                                     gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  g_autoptr(GError) error = nullptr;
  g_autoptr(FlMethodResponse) response =
      fl_method_channel_invoke_method_finish(FL_METHOD_CHANNEL(object), result,
                                             &error);
  if (response == nullptr) {
    g_warning("Failed to prepare Flutter view for hiding: %s", error->message);
  }
  if (self->hide_timeout_id != 0) {
    g_source_remove(self->hide_timeout_id);
    self->hide_timeout_id = 0;
  }
  finish_hiding(self);
  g_object_unref(self);
}

static gboolean hide_window_cb(GtkWidget*, GdkEvent*, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (self->hide_pending) {
    return TRUE;
  }
  self->hide_pending = TRUE;
  self->hide_timeout_id = g_timeout_add_full(
      G_PRIORITY_DEFAULT, 500, hide_timeout_cb, g_object_ref(self),
      g_object_unref);
  fl_method_channel_invoke_method(
      self->window_channel, "prepareToHide", nullptr, nullptr,
      prepare_hide_response_cb, g_object_ref(self));
  return TRUE;
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);
  if (self->window != nullptr) {
    self->hide_pending = FALSE;
    if (self->hide_timeout_id != 0) {
      g_source_remove(self->hide_timeout_id);
      self->hide_timeout_id = 0;
    }
    gtk_widget_show(GTK_WIDGET(self->window));
    gtk_window_present(self->window);
    fl_method_channel_invoke_method(self->window_channel, "restoreAfterShow",
                                    nullptr, nullptr, nullptr, nullptr);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;

  // Use a header bar when running in GNOME as this is the common style used
  // by applications and is the setup most users will be using (e.g. Ubuntu
  // desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Giffer");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
  } else {
    gtk_window_set_title(window, "Giffer");
  }

  gtk_window_set_default_size(window, 980, 700);
  gtk_window_set_resizable(window, TRUE);
  gtk_window_set_keep_above(window, TRUE);
  GdkGeometry geometry = {};
  geometry.min_width = 560;
  geometry.min_height = 440;
  gtk_window_set_geometry_hints(window, nullptr, &geometry, GDK_HINT_MIN_SIZE);
  g_signal_connect(window, "delete-event", G_CALLBACK(hide_window_cb), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#101211");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  FlBinaryMessenger* messenger =
      fl_engine_get_binary_messenger(fl_view_get_engine(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      messenger, "dev.giffer/window", FL_METHOD_CODEC(codec));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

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
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
  g_action_map_add_action_entries(G_ACTION_MAP(application), app_actions,
                                  G_N_ELEMENTS(app_actions), application);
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
  if (self->hide_timeout_id != 0) {
    g_source_remove(self->hide_timeout_id);
    self->hide_timeout_id = 0;
  }
  g_clear_object(&self->window_channel);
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
                                     G_APPLICATION_DEFAULT_FLAGS, nullptr));
}
