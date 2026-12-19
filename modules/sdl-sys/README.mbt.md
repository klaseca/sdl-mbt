# `klaseca/sdl-sys`

Low-level MoonBit bindings to the SDL 3 C API.

This module is the raw FFI layer used by `klaseca/sdl`. Most users should prefer
the high-level `klaseca/sdl` module unless they need direct access to generated
SDL functions, constants, opaque handles, or value structs.

The generated API follows the SDL C API closely. It intentionally does less
validation and owns fewer ergonomics than `klaseca/sdl`.

## Installation

Add the module as a dependency from another MoonBit module:

```sh
moon add klaseca/sdl-sys
```

Follow the [setup instructions](https://github.com/klaseca/sdl-mbt#using-the-installed-library)
to prepare SDL once for the application, or configure an
[existing SDL installation](#native-configuration).

## Optional string parameters

`create_renderer(window, None)` passes `NULL` to SDL, which chooses a rendering
driver. Use `Some(b"software")` to select a driver explicitly. `Some(b"")` is a
non-null empty string and is distinct from `None`.

`insert_tray_entry_at(menu, pos, None, 0)` creates a separator. Labels use
`Some(bytes)`, including `Some(b"")` for an empty label.

## OpenGL function lookup

`gl_get_proc_address(b"glBindFramebuffer")` looks up an OpenGL function for
the current context. `egl_get_proc_address(b"eglQueryString")` looks up a
function in the loaded EGL library. Both return SDL's native function pointer
as `FuncRef[() -> Unit]` and can return a null address. Use the function's
actual native signature when invoking the address through FFI.

## Application events

`register_events(count)` reserves application event types and returns zero on
failure. `push_event(event)` sends a prepared `Event` to SDL's queue and returns
false if the event is filtered or SDL cannot enqueue it. Register application
event types instead of choosing values that might conflict with another library.

`Event()` creates zero-initialized native storage. `set_event_type` sets its
type; `event_type` reads it after delivery. Event contents and payload lifetime
are the caller's responsibility.

A background C producer can create its own `SDL_Event` and call
`SDL_PushEvent(&event)` directly without allocating MoonBit objects or accessing
their reference counts. The event-watch bridge delivers its MoonBit callbacks
on the main thread.

## System theme

`get_system_theme()` returns `SYSTEM_THEME_LIGHT`, `SYSTEM_THEME_DARK` or
`SYSTEM_THEME_UNKNOWN`. Read it on the main thread after video initialization,
and again when SDL delivers `EVENT_SYSTEM_THEME_CHANGED`; no polling is needed.
The getter and constants are generated from SDL's video header.

## Mouse wheel events

For `EVENT_MOUSE_WHEEL`, `event.wheel()` exposes `window_id()`, fractional
`x()`/`y()`, `direction()` and the window-relative pointer coordinates
`mouse_x()`/`mouse_y()`. Compare direction with `MOUSEWHEEL_NORMAL` or
`MOUSEWHEEL_FLIPPED`. These accessors are generated from SDL's event types; applications
do not need to interpret its native byte layout.

Other event members work the same way: `event.window().window_id()` and
`event.key().scancode()`. Getters return views into the shared event buffer;
`event.window().set_data1(800)` updates the event itself. Keep the event's type
consistent with the member being accessed. Reusing the event with `poll_event`
updates retained views too. `copy()` copies structure bytes into independent
storage; native pointer payloads are not deep-copied. The high-level SDL module
materializes owned MoonBit event values before reusing native storage.

## Native Configuration

The FFI package targets native builds and uses `--moonbit-unstable-prebuild` to emit
compiler options and semantic link configuration.

The prebuild script requires Node.js. It reads the build environment directly
from environment variables and writes compiler and linker configuration as JSON
to standard output.

A shared SDL installation is discovered from the first successful source in
this order:

- an explicit `SDL3_INSTALL_PATH`;
- the project installation selected by `klaseca/sdl-setup`;
- `pkg-config sdl3`;
- a vcpkg installed tree selected through `VCPKG_INSTALLED_DIR` or
  `VCPKG_ROOT`;
- prefixes listed in `CMAKE_PREFIX_PATH`;
- compiler include and library path environment variables.

`SDL3_INSTALL_PATH` is only needed for a development package installed outside
the standard discovery mechanisms. It must be an absolute path to an
installation containing matching headers and link libraries:

```text
SDL3_INSTALL_PATH/
├── include/
│   └── SDL3/
│       └── SDL.h
└── lib/
    └── SDL3 link library
```

On Windows, the current integration requires an MSVC-compatible ABI. Download
the `SDL3-devel-<version>-VC.zip` development archive and point
`SDL3_INSTALL_PATH` to the directory inside it that contains `include` and
`lib`.

When building SDL from source, create the same layout with CMake's install step:

```sh
cmake -S path/to/SDL -B path/to/SDL/build
cmake --build path/to/SDL/build --config Release
cmake --install path/to/SDL/build --config Release --prefix path/to/SDL/out
```

Then set `SDL3_INSTALL_PATH` to the absolute path of `path/to/SDL/out`.

The prebuild script emits the resolved library search directory and the
semantic `SDL3` library name on every platform. It does not choose
compiler-specific linker syntax; that translation belongs to MoonBit and the C
compiler configured by the package.

Set `MOON_NATIVE_RESOLVE_DEBUG=1` to print the detected target, every attempted
dependency source, and the reason rejected candidates were not used. Diagnostic
messages are written to standard error and do not affect the prebuild JSON.

Native dependency discovery uses `MOON_HOST_OS` and `MOON_HOST_ARCH`, supplied by
MoonBit. These describe the host operating system and architecture, not a
cross-compilation target. Cross-compilation therefore requires future MoonBit
target metadata or an explicit target when reusing the resolver directly.

`pkg-config` results are accepted only when their linker inputs can be expressed
as semantic library names and search paths. Unsupported options such as
framework or raw linker flags reject that discovery result instead of being
silently discarded. On Windows, use an MSVC-compatible vcpkg triplet such as
`x64-windows`. Set `VCPKG_TARGET_TRIPLET` when more than one compatible triplet
is installed or when the automatically selected triplet does not match the
configured compiler.

If linking SDL dynamically, the runtime library is not enough for linking but
must be available when the built executable starts. Use the platform's normal
loader mechanism: `PATH` or a DLL next to the executable on Windows,
`LD_LIBRARY_PATH`/rpath/system install on Linux, and
`DYLD_LIBRARY_PATH`/`@rpath`/application bundle packaging on macOS.

## API Conventions

Register and remove event watches on the main thread after SDL initialization and
before SDL shutdown. Main-thread events invoke the callback synchronously;
background events are queued for the main-thread SDL event pump. Removal cancels
queued delivery and is idempotent, including from the callback itself.

Event-watch Bytes own copies of SDL's text, editing candidates, drop strings, and
clipboard MIME types. User event data pointers keep their caller-defined lifetime.

Background delivery preserves pending callback order when a callback generates
another event or pumps SDL events.

Generated MoonBit names are lower snake case and remove the SDL prefix:

```text
SDL_CreateWindow -> create_window
SDL_DestroyWindow -> destroy_window
SDL_PollEvent -> poll_event
```

C stub symbols keep the `moonbit_sdl_` prefix:

```text
moonbit_sdl_create_window
moonbit_sdl_poll_event_ffi
```

Extern declarations in MoonBit refer to those C symbols directly.

SDL value structs are represented as byte-backed MoonBit structs. For example:

```mbt nocheck
///|
let rect = @sdl_sys.Rect(0, 0, 640, 480)

///|
let raw : BytesView = rect.as_bytes()
```

`as_bytes()` returns exactly the structure's bytes without copying, including for
nested event views. The view keeps the backing buffer alive and reflects setters
and native buffer reuse. Use `copy().as_bytes()` for an independent snapshot;
native pointer fields remain shallow copies.

`Event` is also byte-backed and exposes generated field accessors:

```mbt nocheck
let event = @sdl_sys.Event()
if @sdl_sys.poll_event(event) {
  let event_type = event.event_type()
}
```

SDL pointer resources are represented as opaque MoonBit types. Generated
constructors return resource handles backed by MoonBit external objects. Owned
handles have native finalizers, while APIs returning unmanaged SDL pointers are
configured explicitly. Generated destroy functions remain available for
deterministic cleanup with `defer`.

```mbt nocheck
let window = @sdl_sys.create_window(@utf8.encode("Example"), 640, 480, 0)
if window.is_null() {
  // Read @sdl_sys.get_error() or let the high-level module handle errors.
}
@sdl_sys.destroy_window(window)
```

The high-level `klaseca/sdl` module wraps these patterns with `SdlError` and
`destroy` methods.

## When To Use This Module

Use `klaseca/sdl-sys` when:

- a high-level wrapper does not exist yet;
- you need direct access to an SDL constant or raw handle;
- you are extending the high-level `klaseca/sdl` module.

For application code, prefer `klaseca/sdl`.
