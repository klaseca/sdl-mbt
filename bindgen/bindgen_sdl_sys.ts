#!/usr/bin/env node

import { existsSync, readFileSync, writeFileSync } from 'node:fs'
import { basename, join } from 'node:path'
import { generateFiles, syncGeneratedFiles } from 'moonbit-bindgen'
import {
  createBindingEmitters,
  formatGenerationSummary,
  lowerBindings,
  loadBindingC,
  createSourceCRegex,
} from 'moonbit-bindgen/c'

import { sdlSysConfig } from './sdl_sys.config.ts'

const source = createSourceCRegex({
  prepareType: (type) =>
    type
      .replace(/\b(?:SDL_DECLSPEC|SDLCALL|SDL_PRINTF_FORMAT_STRING|SDL_MALLOC)\b/g, '')
      .replace(/\bSDL_(?:OUT_Z_CAP|INOUT_Z_CAP|OUT_CAP|INOUT_CAP)\([^)]*\)/g, ''),
  headerOutputBase: (file) => basename(file, '.h').replace(/^SDL_/, '').toLowerCase(),
  headerInclude: (file) => `<SDL3/${file}>`,
  functionPattern: /extern SDL_DECLSPEC (.*?) SDLCALL (SDL_\w+)\((.*?)\);/g,
  constantType: (name) => {
    if (
      name.endsWith('_ADAPTIVE') ||
      name.startsWith('SDL_SYSTEM_THEME_') ||
      name.startsWith('SDL_GL_')
    ) {
      return 'Int32'
    }
    return name.startsWith('SDL_WINDOW_') ? 'UInt64' : 'UInt32'
  },
})

const { api, config, includeDir, outputDir, projectRoot } = loadBindingC({
  bindingName: 'sdl',
  config: sdlSysConfig,
  source,
  baseDir: import.meta.dirname,
  namePrefixes: ['SDL_'],
  ownedCStringFree: 'SDL_free',
})
const binding = lowerBindings(api, config)
const files = generateFiles(binding, createBindingEmitters())
const versionHeader = readFileSync(join(includeDir, 'SDL_version.h'), 'utf8')
const version = ['MAJOR', 'MINOR', 'MICRO'].map(part => {
  const macro = `SDL_${part}_VERSION`
  const match = versionHeader.match(new RegExp(`^#define\\s+${macro}\\s+(\\d+)\\b`, 'm'))
  if (!match) throw new Error(`Missing ${macro} in SDL_version.h`)
  return match[1]
}).join('.')
const setupVersionPath = 'modules/sdl-setup/version_gen.mbt'
const setupVersionFile = join(projectRoot, setupVersionPath)
const previous = existsSync(setupVersionFile) ? readFileSync(setupVersionFile, 'utf8').replaceAll('\r\n', '\n') : ''
const archives = {
  SOURCE: `SDL3-${version}.zip`,
  VC: `SDL3-devel-${version}-VC.zip`,
  DMG: `SDL3-${version}.dmg`,
}

function cachedChecksums() {
  const constants = new Map<string, string>()
  for (const [, name, value] of previous.matchAll(/^\s*const\s+SDL_(\w+)\s*=\s*"([^"]*)"/gm)) {
    constants.set(name, value)
  }
  if (constants.get('VERSION') !== version) return null
  const checksums = new Map<string, string>()
  for (const key of Object.keys(archives)) {
    const digest = constants.get(`${key}_SHA256`)
    if (!digest || !/^[a-f0-9]{64}$/.test(digest)) return null
    checksums.set(key, digest)
  }
  return checksums
}

async function releaseChecksums() {
  const tag = `release-${version}`
  const response = await fetch(`https://api.github.com/repos/libsdl-org/SDL/releases/tags/${tag}`, {
    signal: AbortSignal.timeout(30000),
  })
  if (!response.ok) throw new Error(`Cannot fetch SDL ${tag}: HTTP ${response.status}`)
  const release = await response.json() as { assets: { name: string, digest: string | null }[] }
  const checksums = new Map<string, string>()
  for (const [key, name] of Object.entries(archives)) {
    const digest = release.assets.find(asset => asset.name === name)?.digest
    if (!digest || !/^sha256:[a-f0-9]{64}$/.test(digest)) {
      throw new Error(`Missing or invalid SHA-256 for ${name} in SDL ${tag}`)
    }
    checksums.set(key, digest.slice(7))
  }
  return checksums
}

// Reuse pins independently of comments and formatting in the generated file.
const header = `// Generated from SDL_version.h and SDL release assets by npm run bindgen.\n\n///|\nconst SDL_VERSION = "${version}"\n\n`
const checksums = cachedChecksums() ?? await releaseChecksums()
const setupSource = header + Array.from(checksums, ([key, digest]) =>
  `///|\nconst SDL_${key}_SHA256 = "${digest}"\n`).join('\n')
files.set('sdl_version_gen.json', `${JSON.stringify({ version }, null, 2)}\n`)
const result = syncGeneratedFiles({ outputDir, files })
const changed = [...result.changed]
if (previous !== setupSource) {
  writeFileSync(setupVersionFile, setupSource, 'utf8')
  changed.push(setupVersionPath)
}

console.log(formatGenerationSummary(binding, files))

if (changed.length > 0) {
  console.log(`updated: ${changed.join(', ')}`)
} else {
  console.log('generated files are unchanged')
}
