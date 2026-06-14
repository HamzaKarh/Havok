#include "my_application.h"

int main(int argc, char** argv) {
  // Pin GTK to Wayland on sessions that support it. FALSE = don't
  // overwrite, so users who explicitly set GDK_BACKEND (e.g. =x11) win.
  g_setenv("GDK_BACKEND", "wayland", FALSE);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
