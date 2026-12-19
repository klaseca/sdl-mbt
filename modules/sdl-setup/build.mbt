///|
async fn logged(
  cmake : String,
  args : ArrayView[String],
  log : @path.Path,
) -> Unit {
  let result = @process.run(
    cmake,
    args,
    stdout=ToFile(log.to_string()),
    stderr=DuplicateStdout,
    accepted_exit_code=_ => true,
    no_console_window=true,
  )
  guard result.exit_code == 0 else { fail("CMake failed. See \{log}") }
}

///|
fn source_layout(host : @artifacts.Host) -> @artifacts.Layout {
  match host.os {
    "windows" => layout("lib/SDL3.lib", "bin/SDL3.dll", "bin/SDL3.dll")
    "macos" =>
      {
        required: ["lib/libSDL3.dylib"],
        export_files: Some(["lib/libSDL3*.dylib"]),
      }
    _ => layout("lib/libSDL3.so", "lib/libSDL3.so.0", "lib/libSDL3.so*")
  }
}

///|
fn source_recipe(
  host : @artifacts.Host,
  cmake : String,
) -> (Json, Array[String]) raise {
  let custom : Array[String] = @json.from_json(
    @json.parse(@env.get_env_var("SDL_CMAKE_ARGS").unwrap_or("[]")),
  )
  for option in custom {
    guard !option.has_prefix("-DCMAKE_INSTALL_PREFIX") &&
      !option.has_prefix("-DCMAKE_INSTALL_LIBDIR") &&
      !option.has_prefix("-DCMAKE_INSTALL_INCLUDEDIR") else {
      fail("The recipe sets the SDL installation paths")
    }
  }
  let tools : Map[String, String] = Map([])
  for
    name in [
      "CC", "CXX", "CFLAGS", "CXXFLAGS", "LDFLAGS", "CMAKE_GENERATOR", "CMAKE_TOOLCHAIN_FILE",
      "SDKROOT", "MACOSX_DEPLOYMENT_TARGET", "VCToolsInstallDir",
    ] {
    tools[name] = @env.get_env_var(name).unwrap_or("")
  }
  let key : Json = {
    "source": @json.to_json(source),
    "target": host.target,
    "cmake": cmake,
    "arguments": @json.to_json(custom),
    "toolchain": @json.to_json(tools),
  }
  (key, custom)
}

///|
async fn restore_source(
  store : @artifacts.Store,
  host : @artifacts.Host,
  key : String,
) -> @artifacts.Artifact {
  let cmake = @env.get_env_var("SDL_CMAKE").unwrap_or("cmake")
  store.reinstall_build(key, source_layout(host), async fn(work, output) {
    let dir = work / "build"
    guard @fs.exists((dir / "cmake_install.cmake").to_string()) else {
      fail("No cached SDL build. Run setup with --refresh --from-source.")
    }
    install_output(cmake, dir, output, store.root)
  })
}

///|
async fn build_source(
  store : @artifacts.Store,
  host : @artifacts.Host,
  refresh~ : Bool,
) -> @artifacts.Artifact {
  let cmake = @env.get_env_var("SDL_CMAKE").unwrap_or("cmake")
  let (key, custom) = source_recipe(host, cmake)
  let install = if refresh {
    @artifacts.Store::refresh_build
  } else {
    @artifacts.Store::install_build
  }
  install(store, key, source_layout(host), async fn(
    work,
    output,
    final_output,
  ) {
    let jobs = @string.parse_int(
      @env.get_env_var("SDL_BUILD_JOBS").unwrap_or("4"),
    )
    guard jobs > 0 else { fail("SDL_BUILD_JOBS must be positive") }
    let src = work / "source"
    let dir = work / "build"
    @fs.mkdir(dir.to_string(), recursive=true, allow_existing=true)
    if !@fs.exists(src.to_string()) {
      let staged_source = output.dirname() / "source"
      store.extract(source, staged_source)
      @fs.rename(staged_source.to_string(), src.to_string())
    }
    build(cmake, src, dir, output, final_output, host, custom, jobs, store.root)
  })
}

///|
async fn build(
  cmake : String,
  source : @path.Path,
  work : @path.Path,
  output : @path.Path,
  final_output : @path.Path,
  host : @artifacts.Host,
  custom : Array[String],
  jobs : Int32,
  logs : @path.Path,
) -> Unit {
  let args = [
    "-S",
    source.to_string(),
    "-B",
    work.to_string(),
    "-DCMAKE_BUILD_TYPE=Release",
    "-DSDL_SHARED=ON",
    "-DSDL_STATIC=OFF",
    "-DSDL_TEST_LIBRARY=OFF",
    "-DSDL_TESTS=OFF",
    "-DSDL_EXAMPLES=OFF",
    "-DSDL_INSTALL=ON",
    "-DSDL_INSTALL_DOCS=OFF",
  ]
  if @async.platform is MacOS {
    let arch = if host.library_arch() == "arm64" { "arm64" } else { "x86_64" }
    args.append([
      "-DSDL_FRAMEWORK=OFF",
      "-DCMAKE_INSTALL_NAME_DIR=@rpath",
      "-DCMAKE_OSX_ARCHITECTURES=\{arch}",
    ])
  }
  args.append(custom)
  // CMake also accepts separate "-D" and "NAME=VALUE" arguments.
  args.append([
    "-DCMAKE_INSTALL_PREFIX=\{final_output}",
    "-DCMAKE_INSTALL_LIBDIR=lib",
    "-DCMAKE_INSTALL_INCLUDEDIR=include",
  ])
  // Keep diagnostics when a failed refresh removes its working directory.
  println("Building SDL. Logs: \{logs}")
  logged(cmake, args, logs / "configure.log")
  logged(
    cmake,
    [
      "--build",
      work.to_string(),
      "--config",
      "Release",
      "--parallel",
      jobs.to_string(),
    ],
    logs / "build.log",
  )
  install_output(cmake, work, output, logs)
}

///|
async fn install_output(
  cmake : String,
  work : @path.Path,
  output : @path.Path,
  logs : @path.Path,
) -> Unit {
  logged(
    cmake,
    [
      "--install",
      work.to_string(),
      "--config",
      "Release",
      "--prefix",
      output.to_string(),
    ],
    logs / "install.log",
  )
}
