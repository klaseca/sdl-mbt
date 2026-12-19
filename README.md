# SDL bindings for MoonBit

[![Mooncakes Version](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fmooncakes.io%2Fapi%2Fv0%2Fmanifest%2Fklaseca%2Fsdl&query=version&prefix=v&label=sdl&color=d08700)](https://mooncakes.io/docs/klaseca/sdl)
[![Mooncakes Version](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fmooncakes.io%2Fapi%2Fv0%2Fmanifest%2Fklaseca%2Fsdl-sys&query=version&prefix=v&label=sdl-sys&color=d08700)](https://mooncakes.io/docs/klaseca/sdl-sys)

This repository contains three MoonBit modules for SDL 3.

- `klaseca/sdl-sys`: generated low-level bindings to the SDL C API.
- `klaseca/sdl`: a higher-level MoonBit API built on top of `sdl-sys`.
- `klaseca/sdl-setup`: project-local preparation of SDL.

The bindings target native builds. The public API is still evolving;
the project is intended to grow from the window, event, tray, renderer, and
texture APIs that are already present.

## OpenGL presentation

For OpenGL presentation, create a `Window(opengl=true, ...)` and an owned
`GlContext(window)`. Set context attributes through `sdl-sys` before creating the
window. `make_current()`, `set_swap_interval()` and `swap()` operate on the
creating UI thread. Release graphics resources first, then explicitly
`context.destroy()` before destroying the window. OpenGL contexts are manually
owned and do not use a GC finalizer.

## Using the installed library

Use the MoonBit toolchain recorded in [`.moonbit-version`](.moonbit-version),
Node.js and a native C compiler. Windows requires an MSVC-compatible
toolchain. Run the following command in the application module containing
`moon.mod`. From a workspace root, use `moon -C <member> add klaseca/sdl` instead.

```sh
moon add klaseca/sdl
```

Run the setup command once from
the directory containing `moon.work` for a workspace or `moon.mod` for a standalone
application. Ordinary Moon commands then use the selected SDL installation,
including from a fresh terminal.

```sh
moonx klaseca/sdl-setup/cmd
moon build
moon test
moon run .
```

Setup prepares SDL in `_build/.artifacts/sdl` using the exact release from
[`SDL_VERSION`](modules/sdl-setup/version_gen.mbt). Bindgen derives it from the
SDL submodule headers. Windows and macOS use the upstream
development archives. Add `--from-source` to build with CMake instead.
See [source build settings](modules/sdl-setup/README.md#source-build-settings)
to configure CMake and parallel builds.
Pass the same `--target-dir` to setup and Moon when using a custom build
directory. Add `--offline` to prepare SDL from cached inputs.
Both the project build hook and `--stage` require the exact SDL
version recorded by bindgen. Run setup again after updating the bindings.

### Recover a damaged installation

> **Warning:** `moon clean` removes the SDL installation and its cache under
> `_build/.artifacts/sdl`. After cleaning, run `moonx klaseca/sdl-setup/cmd`
> again with your original build options. `--reinstall` requires the local cache.

Use `moonx klaseca/sdl-setup/cmd --reinstall` to restore files from the
local cache without downloading or compiling. Use `--refresh` if the cache
itself is damaged. On Windows and macOS, use `--from-source --refresh` to rebuild from source.
After updating the bindings or setup package, run ordinary setup first.
See the [setup options](modules/sdl-setup/README.md) for details.

### Linux

Install development headers and the shared library for SDL 3 using your
distribution's package manager. Use the release pinned by setup or a compatible
newer build. Verify discovery with
`pkg-config --modversion sdl3`, then build with `moon build`. For an unpacked
installation with `include/SDL3` and `lib`, set `SDL3_INSTALL_PATH` before
running Moon.

On Linux, the setup command downloads and builds SDL's pinned source archive.
A windowed source build needs CMake, a build tool such as Make or Ninja, a C/C++
toolchain, and development packages for the chosen window system. See the
[SDL Linux build guide](https://wiki.libsdl.org/SDL3/README-linux) for X11 and
Wayland dependencies.

## Existing SDL installations

For a manually unpacked installation, set `SDL3_INSTALL_PATH` to the absolute
directory containing `include/SDL3/SDL.h` and `lib`. On Linux, run the
executable package with both paths set.

```sh
SDL3_INSTALL_PATH=/opt/SDL3 LD_LIBRARY_PATH=/opt/SDL3/lib moon run .
```

On Windows x64, unpack `SDL3-devel-<version>-VC.zip` and run the following
in PowerShell.

```powershell
$env:SDL3_INSTALL_PATH = "C:\Libraries\SDL3"
$env:PATH = "$env:SDL3_INSTALL_PATH\lib\x64;$env:PATH"
moon run .
```

For local development, initialize the SDL submodule, then build and install it:

```sh
git submodule update --init --recursive externals/SDL
cmake -S externals/SDL -B externals/SDL/build
cmake --build externals/SDL/build --config Release
cmake --install externals/SDL/build --config Release --prefix externals/SDL/out
```

Set `SDL3_INSTALL_PATH` to the absolute path of `externals/SDL/out`. Relative
paths are rejected. This uses the same `include`/`lib` layout as any other
manually installed SDL development package.

If automatic discovery fails, set `MOON_NATIVE_RESOLVE_DEBUG=1` before running
`moon` to print every attempted dependency source and its rejection reason to
standard error.

The prebuild script reads the build environment directly from environment
variables. `MOON_HOST_OS` and `MOON_HOST_ARCH`, supplied by MoonBit, select the
native library layout. They describe the host, so automatic discovery supports
native host builds; cross-compilation still needs target metadata from MoonBit.
Set `VCPKG_TARGET_TRIPLET` when vcpkg contains multiple compatible triplets or
its automatic choice does not match the configured compiler.

## Runtime Shared Library

Project-local setup supplies SDL's runtime path for ordinary builds. When
packaging the executable, run the setup command again with `--stage dist` to
export the currently selected runtime. Use the same `--target-dir` as the build
and place the exported files beside the executable.

For an existing installation selected outside setup, make the shared library
discoverable before running the executable.

- Windows: expose `SDL3.dll` through `PATH`, copy it next to the executable in
  your packaging step, or use a system/package-manager installation.
- Linux: install SDL system-wide, configure an rpath in your application build,
  or expose the directory containing `libSDL3.so` through `LD_LIBRARY_PATH`.
- macOS: install SDL system-wide, package `libSDL3.dylib` with the application
  and configure `@rpath`, or expose it through `DYLD_LIBRARY_PATH` for local
  development.

## Building

Native builds need a C compiler and use Node.js to run the prebuild script.
The Node.js version is recorded in `package.json`.

With an existing SDL installation, run examples directly:

```sh
moon run examples/basic_window
moon run examples/texture
moon run examples/tray
```

Run checks:

```sh
moon check
moon test
```

Regenerate package interfaces after public API changes:

```sh
moon info
```

Format MoonBit files:

```sh
moon fmt
```

## Binding Generation

The low-level `sdl-sys` module is generated from the SDL headers. See the
[binding generation guide](bindgen/README.md) when updating SDL declarations or
the SDL-specific binding policy.

## Documentation

Module documentation:

- [`klaseca/sdl`](modules/sdl/README.mbt.md)
- [`klaseca/sdl-sys`](modules/sdl-sys/README.mbt.md)
