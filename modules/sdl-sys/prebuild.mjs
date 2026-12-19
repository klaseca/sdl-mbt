#!/usr/bin/env node

import path from 'node:path'
import { nativeProvider, resolveNativeDependency } from './native-dependency.mjs'
import { projectSdk, runtimePaths, windowsRuntime } from './project-sdk.mjs'
import sdlVersion from './src/sdl_version_gen.json' with { type: 'json' }

const setupCommand = 'moonx klaseca/sdl-setup/cmd'

const installed = process.env.SDL3_INSTALL_PATH ? null : projectSdk('sdl', sdlVersion.version, setupCommand)

const sdlInstallLayout = {
  includeDirectories: (installPath) => [path.join(installPath, 'include')],
  libraryDirectories: (installPath, layout) => {
    const baseDirs = [
      path.join(installPath, 'lib', layout.architecture),
      path.join(installPath, 'lib'),
    ]

    if (layout.platform === 'windows') {
      return [...baseDirs, path.join(installPath, layout.architecture), installPath]
    }

    return [...baseDirs, path.join(installPath, 'lib64')]
  },
}

const sdl = resolveNativeDependency({
  packageName: 'klaseca/sdl-sys',
  setupCommand,
  headers: ['SDL3/SDL.h'],
  providers: [
    nativeProvider.envInstallPath('SDL3_INSTALL_PATH', sdlInstallLayout),
    ...(installed ? [
      nativeProvider.projectInstallPath(installed, sdlInstallLayout, setupCommand),
    ] : []),
    nativeProvider.pkgConfig('sdl3'),
    nativeProvider.vcpkg(sdlInstallLayout),
    nativeProvider.cmakePrefixPath(sdlInstallLayout),
    nativeProvider.toolchainSearchPaths,
  ],
  platformAliases: {
    win32: 'windows',
    darwin: 'macos',
  },
  architectureAliases: {
    ia32: 'x86',
    x86_64: 'x64',
    aarch64: 'arm64',
  },
  library: {
    linkName: 'SDL3',
    files: {
      windows: ['SDL3.lib'],
      macos: ['libSDL3.dylib'],
      android: ['libSDL3.so'],
      freebsd: ['libSDL3.so'],
      linux: ['libSDL3.so'],
      openbsd: ['libSDL3.so'],
    },
  },
})

const directories = sdl.linkConfig.link_search_paths
const runtime = !installed ? null : process.env.MOON_HOST_OS === 'windows'
  ? windowsRuntime('sdl', 'SDL3.dll', [...directories, path.join(installed, 'bin')], setupCommand)
  : { linkFlags: runtimePaths(directories, path.join(installed, 'Frameworks')) }

process.stdout.write(
  JSON.stringify({
    vars: {
      SDL_STUB_CC_FLAGS: `${sdl.compileFlags}${runtime?.compileFlags ?? ''}`,
    },
    link_configs: [{ ...sdl.linkConfig, ...(runtime ? { link_flags: runtime.linkFlags } : {}) }],
  }),
)
