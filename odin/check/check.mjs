// Plays the Odin rules against the web game's engine. Every board and event has to be the same.
//
//   node odin/build.mjs test

import { readFileSync } from 'node:fs'

const HEADER = 9
const CELLS = HEADER + 16
const BOARD = CELLS + 128

async function open(path) {
  const { instance } = await WebAssembly.instantiate(readFileSync(path), {
    env: {}, odin_env: new Proxy({}, { get: (_, name) => () => { throw new Error(`the Odin rules called ${String(name)}`) } }),
  })
  const e = instance.exports
  e.start?.()
  return {
    ...e,
    board: () => new Uint32Array(e.memory.buffer, e.boardAddress(), BOARD),
    out: (n) => new Uint32Array(e.memory.buffer, e.outAddress(), n),
  }
}

const zig = await open(new URL('../../src/engine.wasm', import.meta.url))
const odin = await open(process.argv[2])

let seed = 1
const random = (n) => (seed = (Math.imul(seed, 1103515245) + 12345) >>> 0, Math.floor((seed / 2 ** 32) * n))

function same(what, a, b) {
  const i = a.findIndex((n, k) => n !== b[k])
  if (a.length === b.length && i < 0) return
  throw new Error(`${what} differs at ${i}: ${a[i]} on the web, ${b[i]} in Odin`)
}
const sameBoard = (what) => {
  const { 2: w, 3: h } = zig.board()
  same(what, zig.board().slice(0, CELLS + w * h), odin.board().slice(0, CELLS + w * h))
}

const counts = { games: 0, moves: 0, merges: 0, events: 0 }

/** Plays one game to its end. `mix` puts boosters, crates and ice on random cells first. */
function playGame(level, start, mix) {
  zig.create(level, start)
  odin.create(level, start)
  sameBoard(`level ${level}, seed ${start}: the new board`)
  const moves = []
  if (mix) {
    const board = zig.board()
    for (let i = CELLS; i < CELLS + board[2] * board[3]; i++) {
      if ((board[i] & 7) !== 1 || random(4)) continue
      const kind = 1 + random(6)
      board[i] = ((board[i] & ~0x7f) | kind | ((kind === 6 ? 0 : random(board[4])) << 3) | (kind === 1 ? 64 : 0)) >>> 0
    }
    odin.board().set(board)
  }
  while (zig.board()[6] === 0) {
    const cells = zig.board()[2] * zig.board()[3]
    const cell = random(cells)
    const where = `level ${level}, seed ${start}, move ${moves.length + 1} on cell ${cell}`
    if (zig.canTap(cell) !== Number(odin.canTap(cell))) throw new Error(`${where}: canTap differs`)
    const size = zig.group(cell)
    const group = zig.out(size).slice()
    if (odin.group(cell) !== size) throw new Error(`${where}: the group differs`)
    same(`${where}: the group`, group, odin.out(size))
    const booster = (zig.board()[CELLS + cell] & 7) >= 2 && (zig.board()[CELLS + cell] & 7) <= 5
    const length = zig.play(cell)
    if (odin.play(cell) !== length) throw new Error(`${where}: the number of events differs`)
    same(`${where}: the events`, zig.out(length), odin.out(length))
    sameBoard(where)
    if (!length) continue
    moves.push(cell)
    counts.moves++
    counts.events += length / 4
    if (booster && size > 1) counts.merges++
  }
  counts.games++
  return moves
}

if (zig.levelCount() !== odin.levelCount()) throw new Error('the number of levels differs')
for (let size = 0; size < 20; size++) if (zig.boosterFor(size) !== odin.boosterFor(size)) throw new Error('boosterFor differs')

function replay(code) {
  ;[...code].forEach((ch, i) => (odin.out(1024)[i] = ch.charCodeAt(0)))
  const length = odin.replay(code.length)
  return length ? String.fromCharCode(...odin.out(length)) : null
}

const until = Date.now() + 15_000
for (let round = 0; Date.now() < until && round < 400; round++) {
  for (let level = 1; level <= zig.levelCount(); level++) {
    playGame(level, random(2 ** 32), true)
    const start = random(2 ** 32)
    const moves = playGame(level, start, false)
    const code = `1-${level}-${start.toString(36)}-${moves.map((m) => m.toString(36).padStart(2, '0')).join('')}`
    if (replay(code) !== code) throw new Error(`replay ${code} came back as ${replay(code)}`)
    sameBoard(`replay ${code}`)
  }
}
for (const bad of ['hello', '', '999-1-1-00', '1-0-1-', '1-9999-1-', '1-1-1-0', '1-1-1-zz', '1-1-zzzzzzz-', '1-1-1-0G'])
  if (replay(bad) !== null) throw new Error(`"${bad}" was taken for a replay code`)

if (!counts.merges) throw new Error('no boosters were merged, so that was not checked')
console.log(`Same as the web game: ${counts.games} games, ${counts.moves} moves (${counts.merges} merging boosters), ${counts.events} events`)
