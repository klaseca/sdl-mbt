#if defined(_WIN32) && defined(MOONBIT_SDL_PROJECT_RUNTIME)
#include <windows.h>
#include "sdl-project-runtime.h"

static void __cdecl preload_sdl(void) {
    if (LoadLibraryExW(L"SDL3.dll", NULL,
                       LOAD_LIBRARY_SEARCH_APPLICATION_DIR | LOAD_LIBRARY_SEARCH_SYSTEM32) == NULL) {
        LoadLibraryExW(SDL_PROJECT_RUNTIME, NULL,
                       LOAD_LIBRARY_SEARCH_DLL_LOAD_DIR | LOAD_LIBRARY_SEARCH_DEFAULT_DIRS);
    }
}

#pragma section(".CRT$XCU", read)
__declspec(allocate(".CRT$XCU"))
void (__cdecl *const moonbit_sdl_preload)(void) = preload_sdl;
#endif
