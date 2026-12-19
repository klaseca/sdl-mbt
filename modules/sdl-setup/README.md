# SDL setup

Run this command from the standalone application root or workspace root.
See the [installation guide](https://github.com/klaseca/sdl-mbt#using-the-installed-library) for prerequisites.

```sh
moonx klaseca/sdl-setup/cmd
```

| Option | Effect |
| --- | --- |
| `--target-dir DIR` | Use the same build directory as Moon. |
| `--from-source` | Build with CMake on Windows or macOS. Linux always builds from source. |
| `--offline` | Use cached inputs only. Compilation is allowed. |
| `--reinstall` | Restore files from the local cache without downloading or compiling. |
| `--refresh` | Extract the release archive again or build from clean source and build directories. |
| `--stage DIR` | Export the selected runtime beside the application executable. |

## Source build settings

SDL builds from source on Linux. On Windows and macOS, pass `--from-source`
to use these environment variables.

| Variable | Default | Purpose |
| --- | --- | --- |
| `SDL_CMAKE` | `cmake` | CMake executable name or path. |
| `SDL_CMAKE_ARGS` | `[]` | JSON array of extra configure arguments, for example `["-DSDL_TESTS=OFF"]`. |
| `SDL_BUILD_JOBS` | `4` | Positive integer limiting parallel build jobs. |

Setup controls the installation prefix, library and include directories.
Changing the CMake executable or configure arguments selects a different
build cache. Changing only the job count reuses the same cache.

## Application scripts

```mbtx
----
import {
  "klaseca/sdl-setup@0.1.0" @setup,
}
----

async fn main {
  ignore(@setup.prepare())
}
```

Use `prepare(refresh=true)` for a fresh installation and `reinstall()` for
recovery. After upgrading the bindings or setup package, run `prepare()` to
apply the current recipe. Recovery reuses the saved build for the same SDK version.

## Recover a damaged installation

> **Warning:** `moon clean` removes the SDL installation and its cache from
> the build directory. After cleaning, run setup again with your original
> build options. `--reinstall` requires the local cache.

Setup checks for required libraries on reuse. It does not scan headers or
verify installed file contents. If files under `_build/.artifacts/sdl` were
changed or deleted, run the following from the same project root and pass
the same `--target-dir`, if used.

```sh
moonx klaseca/sdl-setup/cmd --reinstall
```

On Windows and macOS this extracts the cached release archive after checking
its SHA-256. For a source build, setup runs only `cmake --install` using the
cached build tree. The project selection remembers a source build, including
its original toolchain settings. Keep CMake available. If the selection is
missing, repeat the original settings and `--from-source` when applicable.

If the cached inputs are missing or damaged, use `--refresh`. This creates
a clean source and build tree for source builds. On Windows and macOS add
`--from-source --refresh` for a full rebuild. Otherwise setup prepares the
release archive again.

`--reinstall` never downloads or compiles. It fails if the local inputs are
unavailable. Run `--stage` separately after recovery. Staging stops if
`SDL3_INSTALL_PATH` points to a different SDK. Unset it and rebuild before
staging, or package the external runtime yourself.

