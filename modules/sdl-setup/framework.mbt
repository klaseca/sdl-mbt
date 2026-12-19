///|
async fn macos_framework(root : @path.Path, arch : String) -> @path.Path {
  let plist = @process.run(
    "plutil",
    ["-convert", "json", "-o", "-", (root / "Info.plist").to_string()],
    stdout=Collect,
    accepted_exit_code=code => code == 0,
  )
  let info = @json.parse(plist.stdout_text())
  guard info is { "AvailableLibraries": Array(libraries), .. } else {
    fail("Missing AvailableLibraries in SDL XCFramework Info.plist")
  }
  for library in libraries {
    if library
      is {
        "SupportedPlatform": "macos",
        "SupportedArchitectures": Array(architectures),
        "LibraryIdentifier": String(identifier),
        "LibraryPath": "SDL3.framework",
        ..
      } &&
      architectures.contains(Json::string(arch)) {
      guard identifier.has_prefix("macos-") &&
        identifier
        .iter()
        .all(c => {
          (c >= 'a' && c <= 'z') ||
          (c >= '0' && c <= '9') ||
          c == '-' ||
          c == '_'
        }) else {
        fail("Invalid SDL XCFramework library identifier: \{identifier}")
      }
      return root / @path.Path(identifier) / "SDL3.framework"
    }
  }
  fail("SDL XCFramework has no macOS framework for \{arch}")
}

///|
async fn unpack_framework(
  archive : @path.Path,
  output : @path.Path,
  arch : String,
) -> Unit {
  let arch = if arch == "x64" { "x86_64" } else { arch }
  let mount = output.dirname() / "mount"
  let mount_path = mount.to_string()
  @fs.mkdir(mount_path)
  defer @async.protect_from_cancel(() => {
    @fs.remove(mount_path, allow_missing=true)
  })
  ignore(
    @process.run(
      "hdiutil",
      [
        "attach",
        "-readonly",
        "-nobrowse",
        "-mountpoint",
        mount_path,
        archive.to_string(),
      ],
      stdout=Discard,
      accepted_exit_code=code => code == 0,
    ),
  )
  defer @async.protect_from_cancel(() => {
    ignore(
      @process.run("hdiutil", ["detach", mount_path], stdout=Discard, accepted_exit_code=code => {
        code == 0
      }),
    )
  })
  let framework = macos_framework(mount / "SDL3.xcframework", arch)
  let frameworks = output / "Frameworks"
  @fs.mkdir(frameworks.to_string(), recursive=true)
  ignore(
    @process.run(
      "ditto",
      [framework.to_string(), (frameworks / "SDL3.framework").to_string()],
      accepted_exit_code=code => code == 0,
    ),
  )
  @fs.mkdir((output / "include").to_string())
  @fs.mkdir((output / "lib").to_string())
  @fs.symlink(
    target="../Frameworks/SDL3.framework/Headers",
    (output / "include" / "SDL3").to_string(),
  )
  @fs.symlink(
    target="../Frameworks/SDL3.framework/SDL3",
    (output / "lib" / "libSDL3.dylib").to_string(),
  )
}
