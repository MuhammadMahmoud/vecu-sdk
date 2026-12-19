#include <stdio.h>
#include <sys/utsname.h>
#include "vecu/greet.h"

const char *vecu_greet(void)
{
    static char buf[256];
    struct utsname u;
    if (uname(&u) != 0) {
        return "hello from an unknown system";
    }
    snprintf(buf, sizeof buf, "hello from %s %s on %s (%s)", u.sysname, u.release, u.nodename, u.machine);
    return buf;
}
