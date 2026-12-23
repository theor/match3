// The game's rules, as plain functions on a plain State.
// The rules themselves are written in Zig (engine/rules.zig, now only in the git history) and run here as WebAssembly. The balancing
// tool runs the same code. After changing anything in engine/, run `npm run engine`.
// Same level + same seed + same moves = same board, always.

import wasm from './engine.wasm?inline' // inside the bundle, so it also loads within an iOS web view

/** Goes up when a change in engine/ would alter old replays. */
export const RULES_VERSION = 1

export type TileType = 'animal' | 'rocketH' | 'rocketV' | 'bomb' | 'disco' | 'crate'
export type Tile = {
  id: number
  type: TileType
  color: number
  /** An animal in ice: the first blast only thaws it. It falls like any other. */
  frozen?: true
}
export type Goal = { target: number | 'crate' | 'ice'; left: number }

export type State = {
  level: number
  seed: number
  rng: number
  nextId: number
  width: number
  height: number
  colors: number
  /** Row by row from the bottom: index = y * width + x. */
  cells: (Tile | null)[]
  /** Cells that are not part of the board. Left out when there are none. */
  holes?: number[]
  goals: Goal[]
  movesLeft: number
  status: 'playing' | 'won' | 'lost'
}

export type Blast = { type: 'rocketH' | 'rocketV' | 'bomb' | 'disco'; index: number; tick: number }

/** What a move did, in order, for the view to animate. Ticks are a delay in small equal units. */
export type Step =
  | {
      type: 'clear'
      tiles: { id: number; index: number; tick: number }[]
      thawed: { id: number; index: number; tick: number }[]
      blasts: Blast[]
      created?: { index: number; tile: Tile }
    }
  | { type: 'transform'; tiles: { index: number; tile: Tile }[] }
  | { type: 'fall'; moves: { id: number; index: number }[]; spawns: { tile: Tile; index: number; fromY: number }[] }
  | { type: 'shuffle'; tiles: { id: number; index: number }[] }

// ---------- Talking to the engine ----------

type Engine = {
  memory: WebAssembly.Memory
  boardAddress(): number
  outAddress(): number
  levelCount(): number
  boosterFor(groupSize: number): number
  create(level: number, seed: number): void
  group(index: number): number
  canTap(index: number): number
  play(index: number): number
}

const bytes = Uint8Array.from(atob(wasm.slice(wasm.indexOf(',') + 1)), (ch) => ch.charCodeAt(0))
const engine = (await WebAssembly.instantiate(bytes)).instance.exports as Engine

// The layout is described in engine/wasm.zig. The engine never grows its memory, so these stay valid.
const HEADER = 9
const MAX_GOALS = 8
const CELLS = HEADER + 2 * MAX_GOALS
const board = new Uint32Array(engine.memory.buffer, engine.boardAddress(), CELLS + 128)
const out = new Uint32Array(engine.memory.buffer, engine.outAddress(), 4 * 1024)

const KINDS = [null, 'animal', 'rocketH', 'rocketV', 'bomb', 'disco', 'crate'] as const
const HOLE = 7
const STATUSES = ['playing', 'won', 'lost'] as const
const TARGETS: Record<'crate' | 'ice', number> = { crate: 8, ice: 9 }

const packTile = (t: Tile) => (KINDS.indexOf(t.type) | (t.color << 3) | (t.frozen ? 64 : 0) | (t.id << 7)) >>> 0

function unpackTile(n: number): Tile {
  const tile: Tile = { id: n >>> 7, type: KINDS[n & 7]!, color: (n >>> 3) & 7 }
  if (n & 64) tile.frozen = true
  return tile
}

/** Hands a board to the engine. */
function send(s: State) {
  board.set([s.rng, s.nextId, s.width, s.height, s.colors, s.movesLeft, STATUSES.indexOf(s.status), s.goals.length])
  s.goals.forEach(({ target, left }, i) =>
    board.set([typeof target === 'string' ? TARGETS[target] : target, left], HEADER + 2 * i),
  )
  s.cells.forEach((tile, i) => (board[CELLS + i] = tile ? packTile(tile) : 0))
  for (const i of s.holes ?? []) board[CELLS + i] = HOLE
}

/** Brings the engine's board back into `s`. Tiles that didn't change stay the same objects. */
function receive(s: State) {
  s.rng = board[0]
  s.nextId = board[1]
  s.movesLeft = board[5]
  s.status = STATUSES[board[6]]
  s.goals.forEach((g, i) => (g.left = board[HEADER + 2 * i + 1]))
  const known = new Map(s.cells.flatMap((t) => (t ? [[packTile(t), t] as const] : [])))
  for (let i = 0; i < s.width * s.height; i++) {
    const n = board[CELLS + i]
    s.cells[i] = n === 0 || n === HOLE ? null : (known.get(n) ?? unpackTile(n))
  }
}

// ---------- Rules ----------

export const LEVEL_COUNT = engine.levelCount()

export function createGame(level: number, seed: number): State {
  if (!Number.isInteger(level) || level < 1 || level > LEVEL_COUNT) throw new Error(`No level ${level}`)
  engine.create(level, seed)
  const [, , width, height, colors, , , goalCount] = board
  const s: State = {
    level,
    seed: seed >>> 0,
    rng: 0,
    nextId: 0,
    width,
    height,
    colors,
    cells: Array(width * height).fill(null),
    goals: Array.from({ length: goalCount }, (_, i) => {
      const target = board[HEADER + 2 * i]
      return { target: target === TARGETS.crate ? 'crate' : target === TARGETS.ice ? 'ice' : target, left: 0 }
    }),
    movesLeft: 0,
    status: 'playing',
  }
  const holes = s.cells.flatMap((_, i) => (board[CELLS + i] === HOLE ? [i] : []))
  if (holes.length) s.holes = holes
  receive(s)
  return s
}

/** The touching animals of one kind, or the touching boosters, around a cell. */
export function groupAt(s: State, index: number): number[] {
  send(s)
  return [...out.subarray(0, engine.group(index))]
}

export const boosterFor = (groupSize: number) => ([null, 'rocket', 'bomb', 'disco'] as const)[engine.boosterFor(groupSize)]

/** The part of a group that a tap clears. The frozen rest only thaws, and doesn't count towards a booster. */
export const clearedFrom = (s: State, group: number[]) => group.filter((i) => !s.cells[i]!.frozen)

export function canTap(s: State, index: number): boolean {
  send(s)
  return !!engine.canTap(index)
}

/** Plays a tap on a cell. Changes the state and returns what happened, or null if the tap does nothing. */
export function applyMove(s: State, index: number): Step[] | null {
  send(s)
  const length = engine.play(index)
  if (!length) return null
  receive(s)
  return readSteps(length)
}

/** Turns the engine's events into steps. The numbers are the order of `Event` in engine/rules.zig. */
function readSteps(length: number): Step[] {
  const steps: Step[] = []
  const clear: Extract<Step, { type: 'clear' }> = { type: 'clear', tiles: [], thawed: [], blasts: [] }
  const transform: Extract<Step, { type: 'transform' }> = { type: 'transform', tiles: [] }
  const fall: Extract<Step, { type: 'fall' }> = { type: 'fall', moves: [], spawns: [] }
  const shuffle: Extract<Step, { type: 'shuffle' }> = { type: 'shuffle', tiles: [] }
  const handlers: ((a: number, b: number, c: number) => unknown)[] = [
    (id, index, tick) => clear.tiles.push({ id, index, tick }),
    (id, index, tick) => clear.thawed.push({ id, index, tick }),
    (kind, index, tick) => clear.blasts.push({ type: KINDS[kind] as Blast['type'], index, tick }),
    (index, tile) => (clear.created = { index, tile: unpackTile(tile) }),
    () => steps.push(clear),
    () => steps.push(transform),
    (index, tile) => transform.tiles.push({ index, tile: unpackTile(tile) }),
    () => steps.push(fall),
    (id, index) => fall.moves.push({ id, index }),
    (tile, index, fromY) => fall.spawns.push({ tile: unpackTile(tile), index, fromY }),
    () => steps.push(shuffle),
    (id, index) => shuffle.tiles.push({ id, index }),
  ]
  for (let i = 0; i < length; i += 4) handlers[out[i]](out[i + 1], out[i + 2], out[i + 3])
  return steps
}
// ---------- Replays ----------

export type Replay = { level: number; seed: number; moves: number[] }

/** version-level-seed-moves, with two characters per move. */
export const encodeReplay = (r: Replay) =>
  [RULES_VERSION, r.level, r.seed.toString(36), r.moves.map((m) => m.toString(36).padStart(2, '0')).join('')].join('-')

export function decodeReplay(code: string): Replay {
  const match = /^(\d+)-(\d+)-([0-9a-z]{1,7})-((?:[0-9a-z]{2})*)$/.exec(code.trim())
  if (!match) throw new Error('This is not a replay code')
  if (Number(match[1]) !== RULES_VERSION) throw new Error('This replay was made with another version of the game')
  return {
    level: Number(match[2]),
    seed: parseInt(match[3], 36) >>> 0,
    moves: (match[4].match(/../g) ?? []).map((m) => parseInt(m, 36)),
  }
}

export function runReplay(r: Replay): State {
  const s = createGame(r.level, r.seed)
  r.moves.forEach((m, i) => {
    if (!applyMove(s, m)) throw new Error(`Move ${i + 1} is not possible on this board`)
  })
  return s
}

/** A short fingerprint of the full state, to check that two runs ended up identical. */
export function hashState(s: State): string {
  let h = 0x811c9dc5
  for (const ch of JSON.stringify(s)) h = Math.imul(h ^ ch.charCodeAt(0), 0x01000193)
  return (h >>> 0).toString(16).padStart(8, '0')
}
