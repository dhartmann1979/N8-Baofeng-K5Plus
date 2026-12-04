// Pseudo-Terminals kennen keine Modemleitungen: diese ioctl-Aufrufe von libserialport hier als erfolgreich melden (nur Test).
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <stdarg.h>
#include <string.h>
#include <sys/ioctl.h>
#include <linux/serial.h>
int ioctl(int fd, unsigned long req, ...) {
  va_list ap; va_start(ap, req); void *arg = va_arg(ap, void *); va_end(ap);
  static int (*real)(int, unsigned long, void *);
  if (!real) real = dlsym(RTLD_NEXT, "ioctl");
  /* Das Testgerät hält das Pseudo-Terminal offen: exklusiv (TIOCEXCL) bliebe es dann für Nicht-root
     gesperrt (EBUSY beim nächsten Öffnen). Am echten USB-Anschluss endet das mit dem Schließen. */
  if (req == TIOCEXCL) return 0;
  int r = real(fd, req, arg);
  if (r < 0 && errno == ENOTTY) {
    if (req == TIOCMGET) { *(int *)arg = TIOCM_DTR | TIOCM_RTS; return 0; }
    if (req == TIOCMSET || req == TIOCMBIS || req == TIOCMBIC || req == TIOCSSERIAL) return 0;
    if (req == TIOCGSERIAL) { memset(arg, 0, sizeof(struct serial_struct)); return 0; }
  }
  return r;
}
