// node odin/web/build.mjs    builds the Odin grid for the browser, into odin/web/out
// Odin compiles the program to a wasm object, then Emscripten compiles sokol and links the two.
// Odin and Emscripten are found through ODIN and EMSDK, or in the home folder; git through GIT or the PATH.

import { spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { gzipSync } from 'node:zlib'

const SOKOL = { url: 'https://github.com/floooh/sokol-odin.git', commit: '30846b244b6fcfa5f630bca72fa639159d51b35f' }

const here = fileURLToPath(new URL('.', import.meta.url))
const sokol = join(here, '../sokol-odin')
const out = join(here, 'out')
const windows = process.platform === 'win32'

function run(command, args, cwd = here) {
  const { status, error } = spawnSync(command, args, { cwd, stdio: 'inherit' })
  if (error) console.error(`${command}: ${error.message}`)
  if (status !== 0) process.exit(status ?? 1)
}

function find(name, places) {
  const found = places.find((place) => place && existsSync(place))
  if (found) return found
  console.error(`${name} was not found. Looked in: ${places.filter(Boolean).join(', ')}`)
  process.exit(1)
}

const odin = find('Odin', [process.env.ODIN, join(homedir(), 'odin/dist', windows ? 'odin.exe' : 'odin')])
const emsdk = find('Emscripten (https://emscripten.org)', [process.env.EMSDK, join(homedir(), 'emsdk')])

// The bindings, at a fixed version
if (!existsSync(join(sokol, 'sokol'))) {
  const git = process.env.GIT ?? 'git'
  mkdirSync(sokol, { recursive: true })
  run(git, ['init', '--quiet'], sokol)
  run(git, ['fetch', '--quiet', '--depth', '1', SOKOL.url, SOKOL.commit], sokol)
  run(git, ['checkout', '--quiet', 'FETCH_HEAD'], sokol)
}

mkdirSync(out, { recursive: true })
const object = join(out, 'grid.o')
run(odin, ['build', '.', '-target:freestanding_wasm32', '-build-mode:obj', '-no-entry-point', '-o:size', '-vet', `-out:${object}`])

// Emscripten is run through its own Python where it has one, as on Windows.
const pythons = join(emsdk, 'python')
const python = existsSync(pythons)
  ? join(pythons, readdirSync(pythons).sort().at(-1), windows ? 'python.exe' : 'bin/python3')
  : 'python3'
process.env.EM_CONFIG = join(emsdk, '.emscripten')
process.env.EMSDK_PYTHON = python // for the tools that Emscripten starts itself
run(python, [
  join(emsdk, 'upstream/emscripten/emcc.py'),
  object,
  join(here, 'main.c'),
  ...['log', 'app', 'gfx', 'glue', 'gl'].map((name) => join(sokol, `sokol/c/sokol_${name}.c`)),
  '-DIMPL', '-DSOKOL_GLES3', '-DNDEBUG', '-Os', '-flto',
  '-sUSE_WEBGL2=1', '-sFILESYSTEM=0', '-sMALLOC=emmalloc', '-sENVIRONMENT=web',
  '--shell-file', join(here, 'shell.html'),
  '-o', join(out, 'index.html'),
])

for (const file of ['index.html', 'index.js', 'index.wasm']) {
  const kB = (n) => `${(n / 1024).toFixed(1)} kB`
  const path = join(out, file)
  console.log(`${file}: ${kB(statSync(path).size)}, ${kB(gzipSync(readFileSync(path)).length)} gzipped`)
}
