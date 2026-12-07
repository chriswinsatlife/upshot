#include <stdlib.h>
#include "macos_hot_reload_boot.h"

__attribute__((constructor)) static void macos_hot_reload_boot(void) {
    unsetenv("DYLD_INSERT_LIBRARIES");
    macos_hot_reload_start();
}
