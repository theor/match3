// npm run engine    tests the Zig rules, then builds src/engine.wasm for the game
// npm run balance   builds the native simulator and runs it
// Zig is found through the ZIG environment variable, the PATH, or a zig folder in the home folder.

import { spawnSync } from 'node:child_process'
import { existsSync, mkdirSync, readdirSync, statSync } from 'node:fs'
import { homedir } from 'node:os'
import { join } from 'node:path'
import { fileURLToPath } from 'node:url'

const engine = fileURLToPath(new URL('.', import.meta.url))
const exe = process.platform === 'win32' ? '.exe' : ''

function findZig() {
  if (process.env.ZIG) return process.env.ZIG
  if (spawnSync('zig', ['version']).status === 0) return 'zig'
  const home = join(homedir(), 'zig')
  const found = existsSync(home) ? readdirSync(home).map((dir) => join(home, dir, `zig${exe}`)).filter(existsSync) : []
  if (found.length) return found.sort().at(-1)
  console.error('Zig 0.17 is needed: https://ziglang.org/download. Then add it to the PATH, or set ZIG to its full path.')
  process.exit(1)
}

function run(command, args) {
  const { status, error } = spawnSync(command, args, { cwd: engine, stdio: 'inherit' })
  if (error) console.error(error.message)
  if (status !== 0) process.exit(status ?? 1)
}

function build() {
  const zig = findZig()
  run(zig, ['test', 'bot.zig', '-O', 'ReleaseSafe'])
  run(zig, ['build-exe', 'wasm.zig', '-target', 'wasm32-freestanding', '-O', 'ReleaseSmall', '-fstrip', '-fno-entry', '-rdynamic', '-femit-bin=../src/engine.wasm'])
  console.log(`src/engine.wasm: ${(statSync(join(engine, '../src/engine.wasm')).size / 1024).toFixed(1)} kB`)
}

const [task, ...args] = process.argv.slice(2)
if (task === 'build') build()
else if (task === 'balance') {
  mkdirSync(join(engine, 'out'), { recursive: true })
  run(findZig(), ['build-exe', 'balance.zig', '-O', 'ReleaseFast', `-femit-bin=out/balance${exe}`])
  run(join(engine, 'out', `balance${exe}`), args)
  if (args.includes('--apply')) build() // the game has to get the new limits too
} else {
  console.error('Use: node engine/run.mjs build | balance')
  process.exit(1)
}
