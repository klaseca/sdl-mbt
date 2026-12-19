///|
let release : String = "https://github.com/libsdl-org/SDL/releases/download/release-\{SDL_VERSION}/"

///|
let source : @artifacts.Archive = {
  url: "\{release}SDL3-\{SDL_VERSION}.zip",
  sha256: SDL_SOURCE_SHA256,
  prefix: "SDL3-\{SDL_VERSION}",
}

///|
let vc : @artifacts.Archive = {
  url: "\{release}SDL3-devel-\{SDL_VERSION}-VC.zip",
  sha256: SDL_VC_SHA256,
  prefix: "SDL3-\{SDL_VERSION}",
}

///|
let dmg : @artifacts.Archive = {
  url: "\{release}SDL3-\{SDL_VERSION}.dmg",
  sha256: SDL_DMG_SHA256,
  prefix: "SDL3.xcframework",
}

///|
fn layout(
  library : String,
  runtime : String,
  runtime_pattern : String,
) -> @artifacts.Layout {
  { required: [library, runtime], export_files: Some([runtime_pattern]), }
}

///|
fn vc_layout(arch : String) -> @artifacts.Layout {
  let lib = @path.Path("lib") / @path.Path(arch)
  let runtime = (lib / "SDL3.dll").to_string()
  layout((lib / "SDL3.lib").to_string(), runtime, runtime)
}

///|
let framework_layout : @artifacts.Layout = {
  required: ["lib/libSDL3.dylib", "Frameworks/SDL3.framework/SDL3"],
  export_files: None,
}

///|
/// Prepare SDL once for the current project. Windows and macOS use release
/// archives by default. Linux and --from-source build the pinned source.
pub async fn prepare(
  target_dir? : String,
  from_source~ : Bool = false,
  refresh~ : Bool = false,
  offline~ : Bool = false,
) -> @artifacts.Artifact {
  let host = @artifacts.host()
  let target_dir = target_dir.map(dir => @path.Path(dir))
  let store = @artifacts.project_store(
    "sdl",
    target_dir?,
    selection=(host, SDL_VERSION),
    offline~,
  )
  if from_source || host.os == "linux" {
    return build_source(store, host, refresh~)
  }
  release_archive(store, host, refresh~)
}

///|
/// Restore the selected build or the platform default from local inputs.
pub async fn reinstall(
  target_dir? : String,
  from_source~ : Bool = false,
) -> @artifacts.Artifact {
  let host = @artifacts.host()
  let target_dir = target_dir.map(dir => @path.Path(dir))
  let store = @artifacts.project_store(
    "sdl",
    target_dir?,
    selection=(host, SDL_VERSION),
  )
  let (store, selected) = store.for_reinstall()
  if selected is Some(key) {
    return restore_source(store, host, key)
  }
  if from_source || host.os == "linux" {
    let (recipe, _) = source_recipe(
      host,
      @env.get_env_var("SDL_CMAKE").unwrap_or("cmake"),
    )
    return restore_source(store, host, @artifacts.cache_key(recipe))
  }
  release_archive(store, host, refresh=true)
}

///|
async fn release_archive(
  store : @artifacts.Store,
  host : @artifacts.Host,
  refresh~ : Bool,
) -> @artifacts.Artifact {
  let arch = host.library_arch()
  let install = if refresh {
    @artifacts.Store::refresh
  } else {
    @artifacts.Store::install
  }
  match host.os {
    "windows" =>
      install(
        store,
        { "archive": @json.to_json(vc), "target": host.target },
        vc_layout(arch),
        async fn(output, _) { store.extract(vc, output) },
      )
    "macos" =>
      install(
        store,
        {
          "archive": @json.to_json(dmg),
          "target": host.target,
          "xcframework": 1,
        },
        framework_layout,
        async fn(output, _) {
          unpack_framework(store.fetch(dmg, extension="dmg"), output, arch)
        },
      )
    _ => fail("No SDL release archive for this platform")
  }
}

///|
/// Export the SDL runtime selected for this project by setup.
pub async fn export_selected_runtime(
  destination : String,
  target_dir? : String,
) -> Unit {
  let host = @artifacts.host()
  let target_dir = target_dir.map(dir => @path.Path(dir))
  let store = @artifacts.project_store("sdl", target_dir?)
  let name = "SDL3_INSTALL_PATH"
  let override_path = match @env.get_env_var(name) {
    None | Some("") => None
    Some(value) => {
      // Match the paired quotes accepted by native-dependency.mjs.
      let path = if value.length() >= 2 &&
        (
          (value.has_prefix("\"") && value.has_suffix("\"")) ||
          (value.has_prefix("'") && value.has_suffix("'"))
        ) {
        value[1:value.length() - 1].to_owned()
      } else {
        value
      }
      Some((name, path))
    }
  }
  let sdk = store.selected(host, SDL_VERSION, override_path?)
  export_runtime(sdk, destination)
}

///|
/// Copy the runtime beside an application executable.
pub async fn export_runtime(
  sdk : @artifacts.Artifact,
  destination : String,
) -> Unit {
  let destination = @path.Path(destination)
  sdk.export_to(destination)
  let framework = sdk.root / "Frameworks" / "SDL3.framework"
  if @fs.exists(framework.to_string()) {
    let staging = destination /
      @path.Path(
        ".sdl-stage-\{@env.rand(12).unwrap().to_array().map(Byte::to_hex).join("")}",
      )
    @fs.mkdir(staging.to_string())
    let next = staging / "SDL3.framework"
    let previous = staging / "previous"
    let final_path = destination / "SDL3.framework"
    defer @async.protect_from_cancel(() => {
      if !@fs.exists(previous.to_string()) {
        @fs.remove(staging.to_string(), recursive=true)
      }
    })
    ignore(
      @process.run("ditto", [framework.to_string(), next.to_string()], accepted_exit_code=code => {
        code == 0
      }),
    )
    @async.protect_from_cancel(() => {
      let replacing = @fs.exists(final_path.to_string())
      if replacing {
        @fs.rename(final_path.to_string(), previous.to_string())
      }
      {
        errdefer @async.protect_from_cancel(() => {
          if replacing {
            @fs.rename(previous.to_string(), final_path.to_string())
          }
        })
        @fs.rename(next.to_string(), final_path.to_string())
      }
      if replacing {
        @fs.remove(previous.to_string(), recursive=true)
      }
    })
  }
}
