import fs from 'node:fs'
import { spawnSync } from 'node:child_process'
import path from 'node:path'
import { createHash } from 'node:crypto'

export function projectSdk(name, version, setupCommand) {
  const build = process.env.MOON_BUILD_DIR
  if (!build) return null
  // Moon locks the active target directory before running prebuild.
  let target = path.resolve(build)
  while (!fs.statSync(path.join(target, '.moon-lock'), { throwIfNoEntry: false })?.isFile()) {
    const parent = path.dirname(target)
    if (parent === target) return null
    target = parent
  }
  const directory = path.join(target, '.artifacts', name)
  const os = process.env.MOON_HOST_OS
  const arch = process.env.MOON_HOST_ARCH
  let abi = ''
  if (os === 'linux') {
    if (!fs.existsSync(directory)) return null
    const result = spawnSync('ldd', ['--version'], { encoding: 'utf8' })
    const libc = `${result.stdout}${result.stderr}`.toLowerCase()
    if (libc.includes('musl')) abi = '-musl'
    else if (result.status === 0 && /glibc|gnu libc|gnu c library/.test(libc)) abi = '-gnu'
    else throw new Error('Cannot identify Linux libc using ldd --version')
  }
  const scoped = path.join(directory, `selection-${os}-${arch}${abi}.json`)
  if (!fs.existsSync(scoped)) return null
  const invalid = `Invalid SDK selection for klaseca/${name}-sys on ${os}/${arch}. Run ${setupCommand} from the project root.`
  let selected
  try {
    selected = JSON.parse(fs.readFileSync(scoped, 'utf8'))
  } catch (cause) {
    throw new Error(invalid, { cause })
  }
  if (selected?.schema_version !== 1 ||
      typeof selected.sdk_version !== 'string' || !selected.sdk_version.trim() ||
      selected.os !== os || selected.arch !== arch ||
      typeof selected.path !== 'string' || !path.isAbsolute(selected.path) ||
      !Array.isArray(selected.layout?.required) ||
      !(selected.layout.export_files == null || Array.isArray(selected.layout.export_files))) {
    throw new Error(invalid)
  }
  if (selected.sdk_version !== version) {
    throw new Error(
      `Incompatible SDK for klaseca/${name}-sys. Expected ${version}, installed ${selected.sdk_version}.\n` +
      `Update the bindings or install a compatible version of klaseca/${name}-setup.`,
    )
  }
  return selected.path
}

const quote = (arg) => {
  const normalized = arg
    .replace(/^\\\\\?\\UNC\\/i, '\\\\')
    .replace(/^\\\\\?\\/, '')
    .replaceAll('\\', '/')
    .replaceAll('"', '\\"')
  return `"${normalized}"`
}

export function runtimePaths(directories, frameworks) {
  const local = process.env.MOON_HOST_OS === 'macos' ? ['@loader_path'] : ['$ORIGIN']
  if (frameworks && process.env.MOON_HOST_OS === 'macos') {
    local.push('@loader_path/Frameworks', frameworks)
  }
  return [...local, ...directories].map(dir => `-Xlinker -rpath -Xlinker ${quote(dir)}`).join(' ')
}

export function windowsRuntime(name, filename, directories, setupCommand) {
  const dll = directories.map(dir => path.join(dir, filename)).find(file => fs.existsSync(file))
  if (!dll) throw new Error(`${name} project SDK is missing ${filename}. Run ${setupCommand} --reinstall with the original setup options.`)
  const macro = name.toUpperCase() + '_PROJECT_RUNTIME'
  // The UTF-8 BOM keeps MSVC from decoding the path with the system code page.
  const header = `\uFEFF#define ${macro} L${JSON.stringify(dll)}\n`
  const key = createHash('sha256').update(header).digest('hex').slice(0, 16)
  const include = path.join(process.env.MOON_BUILD_DIR, key)
  fs.mkdirSync(include, { recursive: true })
  fs.writeFileSync(path.join(include, `${name}-project-runtime.h`), header)
  const symbol = `${process.env.MOON_HOST_ARCH === 'x86' ? '_' : ''}moonbit_${name}_preload`
  return {
    compileFlags: ` -I${quote(include)} -DMOONBIT_${macro}`,
    linkFlags: `/DELAYLOAD:${filename} /INCLUDE:${symbol} delayimp.lib`,
  }
}
