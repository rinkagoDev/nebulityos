// A minimal NebulityOS app: prints a greeting, counts to 5 (one number a
// second, using ticks() rather than any sleep() the SDK doesn't provide),
// then waits for any key before returning control to the shell.
#include "neb_app.h"

extern "C" NEB_APP_ENTRY void app_main(AppApi* api) {
    api->print("Hello from a third-party NebulityOS app!\n");
    api->print("(this flat binary was built outside the kernel tree,\n");
    api->print(" injected onto the NebFS drive, and run with apps.run)\n\n");

    api->print("Counting to 5...\n");
    unsigned int start = api->ticks();
    unsigned int shown = 0;
    while (shown < 5) {
        unsigned int elapsed = api->ticks() - start;
        if (elapsed / 100 > shown) {
            shown = elapsed / 100;
            if (shown > 5) shown = 5;
            api->printDec(shown);
            api->newline();
        }
        api->yield();
    }

    api->print("\nPress any key to exit...\n");
    while (!api->hasChar()) {
        api->yield();
    }
    api->popChar();
    api->print("Goodbye!\n");
}
