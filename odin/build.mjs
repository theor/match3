// node odin/build.mjs run        builds the desktop version and opens it. Also: run LEVEL SEED, or run REPLAY-CODE,
//                                both with `debug` before them for the debug menu
// node odin/build.mjs desktop    builds odin/out/animal-blast.exe
// node odin/build.mjs web        builds odin/out/web, to be put on a web server
// node odin/build.mjs serve      builds it and serves it, also to phones on the same Wi-Fi. Also: serve PORT
// node odin/build.mjs watch      builds the desktop version, then rebuilds and relaunches it on change.
//                                Also: the words to launch it with, as for run
// node odin/build.mjs watch-web  serves the web version, then rebuilds and refreshes pages on change.
//                                Also: serve PORT
// node odin/build.mjs watch-hot  the hot-reload loop for the desktop: the game builds as a library,
//                                a host owns the window, and a change swaps the library in place.
//                                Set up for the Mac for now.
// node odin/build.mjs test       compares the rules with recorded games, and plays whole games without a window, and the bots
// node odin/build.mjs record     records those games again, after changing a rule on purpose
// node odin/build.mjs balance    measures how hard the levels are, see BALANCING.md
// node odin/build.mjs score      scores what might make the levels fun, see LEVEL-DESIGN.md
// node odin/build.mjs shader     translates shader.glsl again, with sokol-shdc from SHDC or ~/sokol-tools
// node odin/build.mjs sheet      draws every visual into out/sprite-sheet.png, see sheet/
// Odin and Emscripten are found through ODIN and EMSDK, or in the home folder; git through GIT or the PATH.

import { spawn, spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync, readdirSync, rmSync, statSync, writeFileSync } from 'node:fs'
import { createServer } from 'node:http'
import { homedir, networkInterfaces } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'
import { gzipSync } from 'node:zlib'

const SOKOL = { url: 'https://github.com/floooh/sokol-odin.git', commit: '30846b244b6fcfa5f630bca72fa639159d51b35f' }
const CLAY = { url: 'https://github.com/nicbarker/clay.git', commit: 'e6cc36941ab2af5d81107617039d6f527a1c660b' }
/** The parts of sokol that the program uses. */
const PARTS = ['log', 'app', 'gfx', 'glue', 'gl']

const here = fileURLToPath(new URL('.', import.meta.url))
const bindings = join(here, 'sokol-odin')
const sokol = join(bindings, 'sokol')
const out = join(here, 'out')
const windows = process.platform === 'win32'

function run(command, args, cwd = here) {
  const { status, error } = spawnSync(command, args, { cwd, stdio: 'inherit' })
  if (error) console.error(`${command}: ${error.message}`)
  lastRunOk = status === 0
  // In the dev loops a save that does not compile yet must not end the loop;
  // everywhere else a failed command still takes the process with it.
  if (status !== 0 && !devLoop) process.exit(status ?? 1)
}

let devLoop = false // set by the watch tasks: builds report, they do not quit
let lastRunOk = true

function fail(message) {
  console.error(message)
  process.exit(1)
}

const find = (name, places) =>
  places.find((place) => place && existsSync(place)) ?? fail(`${name} was not found. Looked in: ${places.filter(Boolean).join(', ')}`)

const kB = (n) => `${(n / 1024).toFixed(1)} kB`

/** Gets the bindings, at a fixed version. */
function fetchSokol() {
  if (existsSync(sokol)) return
  const git = process.env.GIT ?? 'git'
  mkdirSync(bindings, { recursive: true })
  run(git, ['init', '--quiet'], bindings)
  run(git, ['fetch', '--quiet', '--depth', '1', SOKOL.url, SOKOL.commit], bindings)
  run(git, ['checkout', '--quiet', 'FETCH_HEAD'], bindings)
}

/** Gets clay, at a fixed version: the layout library the scenario list is drawn with. */
function fetchClay() {
  const clay = join(here, 'clay')
  if (existsSync(clay)) return
  const git = process.env.GIT ?? 'git'
  mkdirSync(clay, { recursive: true })
  run(git, ['init', '--quiet'], clay)
  run(git, ['fetch', '--quiet', '--depth', '1', CLAY.url, CLAY.commit], clay)
  run(git, ['checkout', '--quiet', 'FETCH_HEAD'], clay)
}

function odin(args, command = 'build', folder = '.') {
  const compiler = find('Odin', [process.env.ODIN, join(homedir(), 'odin/dist', windows ? 'odin.exe' : 'odin')])
  run(compiler, [command, folder, '-vet', '-strict-style', ...args])
}

/** Compiles sokol with Microsoft's compiler, once, to the names the bindings look for. */
function buildWindowsLibraries() {
  const library = (part) => join(sokol, part, `sokol_${part}_windows_x64_d3d11_release.lib`)
  if (PARTS.every((part) => existsSync(library(part)))) return
  const vswhere = find('Visual Studio Build Tools', [join(process.env['ProgramFiles(x86)'], 'Microsoft Visual Studio/Installer/vswhere.exe')])
  const { stdout } = spawnSync(vswhere, ['-products', '*', '-latest', '-property', 'installationPath'], { encoding: 'utf8' })
  const setup = find('The C++ compiler', [join(stdout.trim(), 'VC/Auxiliary/Build/vcvars64.bat')])
  const script = join(out, 'libraries.cmd')
  const lines = PARTS.flatMap((part) => [
    `cl /nologo /c /O2 /DNDEBUG /DIMPL /DSOKOL_D3D11 "c\\sokol_${part}.c" /Fo"${join(out, part)}.obj" || exit /b 1`,
    `lib /nologo /OUT:"${library(part)}" "${join(out, part)}.obj" || exit /b 1`,
  ])
  writeFileSync(script, ['@echo off', `call "${setup}" >nul 2>nul || exit /b 1`, ...lines, ''].join('\r\n'))
  run('cmd.exe', ['/d', '/c', script], sokol)
  for (const file of [script, ...PARTS.map((part) => `${join(out, part)}.obj`)]) rmSync(file)
}

function buildDesktop() {
  if (!windows) fail(process.platform === 'darwin' ? 'Only Windows is set up here. On a Mac, run odin/build_mac.sh instead.' : "Only Windows is set up here. On a Mac or Linux, run the bindings' own build_clibs script first.")
  buildWindowsLibraries()
  const exe = join(out, 'animal-blast.exe')
  odin(['-o:speed', '-subsystem:windows', `-out:${exe}`])
  console.log(`animal-blast.exe: ${kB(statSync(exe).size)}`)
  return exe
}

/** Odin compiles the program to a wasm object, then Emscripten compiles sokol and links the two. */
function buildWeb() {
  // PROFILE=size or PROFILE=speed builds a profiling version beside the real one, see prof.odin.
  const profile = process.env.PROFILE
  const web = join(out, profile ? `web-profile-${profile}` : 'web')
  mkdirSync(web, { recursive: true })
  const object = join(out, profile ? `game-profile-${profile}.o` : 'game.o')
  odin(['-target:freestanding_wasm32', '-build-mode:obj', '-no-entry-point', `-o:${profile ?? 'size'}`, ...(profile ? ['-define:PROFILE=true'] : []), `-out:${object}`])

  const emsdk = find('Emscripten (https://emscripten.org)', [process.env.EMSDK, join(homedir(), 'emsdk')])
  // Emscripten is run through its own Python where it has one, as on Windows.
  const pythons = join(emsdk, 'python')
  const python = existsSync(pythons)
    ? join(pythons, readdirSync(pythons).sort().at(-1), windows ? 'python.exe' : 'bin/python3')
    : 'python3'
  process.env.EM_CONFIG = join(emsdk, '.emscripten')
  if (python !== 'python3') process.env.EMSDK_PYTHON = python // for the tools that Emscripten starts itself. It has to be a full path.
  run(python, [
    join(emsdk, 'upstream/emscripten/emcc.py'),
    object,
    join(here, 'web/main.c'),
    ...PARTS.map((part) => join(sokol, `c/sokol_${part}.c`)),
    join(here, 'clay/bindings/odin/clay-odin/wasm/clay.o'),
    '-DIMPL', '-DSOKOL_GLES3', '-DNDEBUG', '-Os', '-flto',
    '-sUSE_WEBGL2=1', '-sFILESYSTEM=0', '-sMALLOC=emmalloc', '-sENVIRONMENT=web',
    '-sSTACK_SIZE=1MB', '-sINITIAL_MEMORY=32MB',
    '--shell-file', join(here, 'web/shell.html'),
    '-o', join(web, 'index.html'),
  ])
  for (const file of ['index.html', 'index.js', 'index.wasm']) {
    const path = join(web, file)
    console.log(`${file}: ${kB(statSync(path).size)}, ${kB(gzipSync(readFileSync(path)).length)} gzipped`)
  }
}

// The page asks now and then whether the build moved on; the watch tasks answer.
const REFRESH_SCRIPT = `<script>(function () {
  var last = null
  setInterval(function () {
    fetch('/__version', { cache: 'no-store' }).then(function (r) { return r.text() }).then(function (v) {
      if (last !== null && v !== last) location.reload()
      last = v
    }, function () {})
  }, 500)
})()</script>`

function startServer(port, refresh, version = () => '0') {
  const types = { 'index.html': 'text/html; charset=utf-8', 'index.js': 'text/javascript', 'index.wasm': 'application/wasm' }
  const server = createServer((request, response) => {
    if (refresh && request.url.split('?')[0] === '/__version') {
      return response.writeHead(200, { 'content-type': 'text/plain', 'cache-control': 'no-store' }).end(version())
    }
    const file = request.url.split('?')[0].slice(1) || 'index.html'
    if (!Object.hasOwn(types, file)) return response.writeHead(404).end()
    response.writeHead(200, { 'content-type': types[file], 'cache-control': 'no-store' })
    let body = readFileSync(join(out, 'web', file))
    if (refresh && file === 'index.html') body = Buffer.from(body.toString().replace('</body>', REFRESH_SCRIPT + '</body>'))
    response.end(body)
  })
  server.on('error', (error) => fail(error.message))
  server.listen(port, () => {
    const addresses = Object.values(networkInterfaces()).flat().filter((a) => a.family === 'IPv4' && !a.internal)
    for (const host of ['localhost', ...addresses.map((a) => a.address)]) console.log(`http://${host}:${port}`)
  })
}

function serve(port = 5173) {
  buildWeb()
  startServer(port, false)
}

/** Polls the Odin sources and calls onChange once they have been quiet for a moment. */
function watchSources(onChange) {
  const skip = new Set(['out', 'sokol-odin', 'clay', 'node_modules'])
  const found = []
  const walk = (dir) => {
    for (const entry of readdirSync(dir, { withFileTypes: true })) {
      if (entry.isDirectory()) {
        if (!skip.has(entry.name)) walk(join(dir, entry.name))
      } else if (entry.name.endsWith('.odin')) found.push(join(dir, entry.name))
    }
  }
  let last = ''
  let timer = undefined
  setInterval(() => {
    found.length = 0
    walk(here)
    let signature = ''
    for (const file of found) {
      try {
        signature += file + statSync(file).mtimeMs + '\n'
      } catch {
        // gone between listing and statting; the next round sees the rest
      }
    }
    if (last !== '' && signature !== last) {
      clearTimeout(timer)
      timer = setTimeout(onChange, 120)
    }
    last = signature
  }, 200)
}

/** The sokol dylib, once: the host and the game library share the one copy of its state. */
function sokolDylib() {
	if (process.platform !== 'darwin') fail('Hot reload is set up for the Mac for now.')
	const dir = join(sokol, 'dylib')
	const lib = join(dir, 'sokol_dylib_macos_arm64_metal_release.dylib')
	if (existsSync(lib)) return
	mkdirSync(dir, { recursive: true })
	const obj = join(out, 'sokol.o')
	const frameworks = ['Foundation', 'CoreGraphics', 'Cocoa', 'QuartzCore', 'CoreAudio', 'AudioToolbox', 'Metal', 'MetalKit'].flatMap((f) => ['-framework', f])
	run('clang', ['-c', '-O2', '-x', 'objective-c', '-arch', 'arm64', '-DNDEBUG', '-DIMPL', '-DSOKOL_METAL', join(sokol, 'c/sokol.c'), '-o', obj], sokol)
	// The install name is absolute: the host and the game library link against
	// wherever the dylib lives, not against a path relative to someone's cwd.
	run('clang', ['-dynamiclib', '-arch', 'arm64', ...frameworks, '-install_name', lib, '-o', lib, obj], sokol)
	rmSync(obj)
}

/** The dev loop for the desktop: the game builds as a library, and a change swaps it in the running window. */
function watchHot(words) {
	sokolDylib()
	const hot = join(out, 'hot')
	mkdirSync(hot, { recursive: true })
	const hostExe = join(out, 'hot-host')
	const hostSrc = join(here, 'host/main.odin')
	const sokolLib = join(sokol, 'dylib/sokol_dylib_macos_arm64_metal_release.dylib')
	// The host records the sokol dylib's name when it links, so it rebuilds
	// whenever the dylib or its own source moved.
	const stale = !existsSync(hostExe) ||
		statSync(hostExe).mtimeMs < Math.max(statSync(hostSrc).mtimeMs, statSync(sokolLib).mtimeMs)
	if (stale) odin(['-define:SOKOL_DLL=true', '-o:speed', `-out:${hostExe}`], 'build', 'host')
	let n = 0
	const rebuild = () => {
		console.log('building…')
		const t0 = Date.now()
		lastRunOk = true
		n++
		const dll = join(hot, `game-${n}.dylib`)
		try {
			// minimal, not speed: the loop cares about the swap landing now, and
			// the shipping builds stay optimized.
			odin(['-define:SOKOL_DLL=true', '-build-mode:dll', '-o:minimal', `-out:${dll}`], 'build', 'hotlib')
		} catch (error) {
			console.error(error.message)
			return
		}
		if (!lastRunOk) {
			console.log('the build failed; the next change will try again')
			return
		}
		writeFileSync(join(hot, 'current'), String(n))
		for (const f of readdirSync(hot)) {
			const m = /^game-(\d+)\.dylib$/.exec(f)
			if (m && Number(m[1]) <= n - 2) rmSync(join(hot, f))
		}
		console.log(`built ${dll} in ${((Date.now() - t0) / 1000).toFixed(1)}s`)
	}
	rebuild()
	devLoop = true // from here, a save that does not compile yet waits for the next one
	const child = spawn(hostExe, [hot], {
		stdio: 'inherit',
		env: { ...process.env, ANIMAL_BLAST_WORDS: words.join(' ') },
	})
	child.on('exit', () => process.exit(0))
	watchSources(rebuild)
	process.on('SIGINT', () => {
		child.kill()
		process.exit(0)
	})
	console.log('watching the Odin sources: a change rebuilds the library and swaps it in')
}

/** Builds the desktop version the way this platform does, and says nothing else. */
function desktopBuild() {
  if (windows) buildDesktop()
  else if (process.platform === 'darwin') run('sh', ['build_mac.sh'])
  else fail('Only Windows and the Mac are set up here.')
}

/** The dev loop for the desktop: build, launch, and on a change build and relaunch. */
function watchDesktop(words) {
  const exe = join(out, windows ? 'animal-blast.exe' : 'animal-blast')
  let child = null
  const start = () => {
    child = spawn(exe, words, { stdio: 'inherit' })
    child.on('exit', () => (child = null))
  }
  const rebuild = () => {
    console.log('building…')
    lastRunOk = true
    try {
      desktopBuild()
    } catch (error) {
      console.error(error.message)
      return
    }
    if (!lastRunOk) {
      console.log('the build failed; the next change will try again')
      return
    }
    if (child) child.kill()
    start()
  }
  rebuild()
  devLoop = true // from here, a save that does not compile yet waits for the next one
  watchSources(rebuild)
  process.on('SIGINT', () => {
    if (child) child.kill()
    process.exit(0)
  })
  console.log('watching the Odin sources: a change rebuilds and relaunches')
}

/** The dev loop for the web: build, serve, and on a change rebuild and let pages refresh. */
function watchWeb(port = 5173) {
  let version = 0
  const rebuild = () => {
    console.log('building…')
    lastRunOk = true
    buildWeb()
    if (!lastRunOk) {
      console.log('the build failed; the next change will try again')
      return
    }
    version++
    console.log('rebuilt: open pages refresh themselves')
  }
  rebuild()
  devLoop = true
  startServer(port, true, () => String(version))
  watchSources(rebuild)
  console.log('watching the Odin sources: a change rebuilds and refreshes pages')
}

/** The recorded games, as a program or, with "record", to record them again. */
function check(args = []) {
  const exe = join(out, windows ? 'check.exe' : 'check')
  odin(['-o:speed', `-out:${exe}`], 'build', 'check')
  run(exe, args)
}

async function test() {
  check()
  const wasm = join(out, 'check.wasm')
  odin(['-target:freestanding_wasm32', '-no-entry-point', '-o:speed', `-out:${wasm}`], 'build', 'check')
  const missing = new Proxy({}, { get: (_, name) => () => fail(`The rules called ${String(name)} as WebAssembly`) })
  const { instance } = await WebAssembly.instantiate(readFileSync(wasm), { env: missing, odin_env: missing })
  const game = instance.exports.first_difference()
  if (game >= 0) fail(`Game ${game} went differently than recorded as WebAssembly`)
  console.log('And the same as WebAssembly')

  if (windows) buildWindowsLibraries()
  // One at a time, because the tests share the board.
  odin(['-o:speed', '-define:ODIN_TEST_THREADS=1', `-out:${join(out, 'test.exe')}`], 'test')
  for (const folder of ['bots', 'balance', 'design']) odin(['-o:speed', `-out:${join(out, `test-${folder}.exe`)}`], 'test', folder)
}

/** Builds one of the tools that let bots play, and runs it where the user is, so that it finds their files. */
function measure(folder, args) {
  const exe = join(out, windows ? `${folder}.exe` : folder)
  odin(['-o:speed', '-microarch:native', '-no-bounds-check', `-out:${exe}`], 'build', folder)
  run(exe, args, folder === 'design' ? process.cwd() : here)
}

function translateShader() {
  const languages = 'hlsl5:glsl300es:glsl430:metal_macos:metal_ios:metal_sim'
  run(find('sokol-shdc', [process.env.SHDC, join(homedir(), 'sokol-tools', windows ? 'sokol-shdc.exe' : 'sokol-shdc')]), ['-i', 'shader.glsl', '-o', 'shader.odin', '-l', languages, '-f', 'sokol_odin'])
}

const [task, ...words] = process.argv.slice(2)
if (!['run', 'desktop', 'web', 'serve', 'watch', 'watch-web', 'watch-hot', 'test', 'record', 'balance', 'score', 'shader', 'sheet'].includes(task)) fail('Use: node odin/build.mjs run | desktop | web | serve | watch | watch-web | watch-hot | test | record | balance | score | shader | sheet')
mkdirSync(out, { recursive: true })
if (!['balance', 'score', 'record'].includes(task)) {
	fetchSokol()
	fetchClay()
}
if (task === 'balance') measure('balance', words)
else if (task === 'score') measure('design', words)
else if (task === 'record') check(['record'])
else if (task === 'web') buildWeb()
else if (task === 'serve') serve(words[0])
else if (task === 'watch') watchDesktop(words)
else if (task === 'watch-web') watchWeb(words[0])
else if (task === 'watch-hot') watchHot(words)
else if (task === 'test') await test()
else if (task === 'shader') translateShader()
else if (task === 'sheet') {
	const exe = join(out, windows ? 'sheet.exe' : 'sheet')
	odin(['-o:speed', '-microarch:native', `-out:${exe}`], 'build', 'sheet')
	run(exe, words, here)
} else {
  const exe = buildDesktop()
  if (task === 'run') run(exe, words)
}