// The whole game, with no rendering, clock or Math.random.
// Same level + same seed + same moves = same board, always. To keep it that way:
//  - every random choice goes through randomInt(state, n)
//  - integers only, and loops run in a fixed order
//  - bump RULES_VERSION when a change here or in levels.ts would alter old replays

import { LEVELS } from './levels'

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

// ---------- Random ----------

/** mulberry32: 32-bit integer maths, identical on every device. */
function randomInt(s: State, n: number): number {
  s.rng = (s.rng + 0x6d2b79f5) >>> 0
  let t = s.rng
  t = Math.imul(t ^ (t >>> 15), t | 1)
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61)
  return ((t ^ (t >>> 14)) >>> 0) % n
}

// ---------- Setup ----------

export function createGame(level: number, seed: number): State {
  const def = LEVELS[level - 1]
  if (!def) throw new Error(`No level ${level}`)
  const s: State = {
    level,
    seed: seed >>> 0,
    rng: seed >>> 0,
    nextId: 1,
    width: def.width,
    height: def.height,
    colors: def.colors,
    cells: Array(def.width * def.height).fill(null),
    goals: def.goals.map((g) => ({ ...g })),
    movesLeft: def.moves,
    status: 'playing',
  }
  if (def.holes.length) s.holes = [...def.holes]
  for (const index of def.crates) s.cells[index] = newTile(s, 'crate', 0)
  for (let i = 0; i < s.cells.length; i++) {
    if (s.cells[i] || s.holes?.includes(i)) continue
    const tile = newTile(s, 'animal', randomInt(s, s.colors))
    if (def.frozen.includes(i)) tile.frozen = true
    s.cells[i] = tile
  }
  shuffleIfStuck(s)
  return s
}

const newTile = (s: State, type: TileType, color: number): Tile => ({ id: s.nextId++, type, color })

// ---------- Looking at the board ----------

const isBooster = (t: Tile | null) => !!t && t.type !== 'animal' && t.type !== 'crate'

function neighbors(s: State, i: number): number[] {
  const x = i % s.width
  const out: number[] = []
  if (x > 0) out.push(i - 1)
  if (x < s.width - 1) out.push(i + 1)
  if (i >= s.width) out.push(i - s.width)
  if (i + s.width < s.cells.length) out.push(i + s.width)
  return out
}

/** The touching animals of one kind, or the touching boosters, around a cell. */
export function groupAt(s: State, start: number): number[] {
  const first = s.cells[start]
  if (!first || first.type === 'crate') return []
  const joins = (t: Tile | null) =>
    isBooster(first) ? isBooster(t) : t?.type === 'animal' && t.color === first.color
  const seen = new Set([start])
  const out = [start]
  for (let k = 0; k < out.length; k++) {
    for (const n of neighbors(s, out[k])) {
      if (seen.has(n) || !joins(s.cells[n])) continue
      seen.add(n)
      out.push(n)
    }
  }
  return out
}

export function boosterFor(groupSize: number): 'rocket' | 'bomb' | 'disco' | null {
  if (groupSize >= 9) return 'disco'
  if (groupSize >= 7) return 'bomb'
  if (groupSize >= 5) return 'rocket'
  return null
}

/** The part of a group that a tap clears. The frozen rest only thaws, and doesn't count towards a booster. */
export const clearedFrom = (s: State, group: number[]) => group.filter((i) => !s.cells[i]!.frozen)

export const canTap = (s: State, i: number) =>
  s.status === 'playing' && (isBooster(s.cells[i] ?? null) || groupAt(s, i).length >= 2)

// ---------- Playing a move ----------

/** Plays a tap on a cell. Changes the state and returns what happened, or null if the tap does nothing. */
export function applyMove(s: State, index: number): Step[] | null {
  if (!canTap(s, index)) return null
  s.movesLeft--
  const steps: Step[] = []
  if (isBooster(s.cells[index])) fireBoosters(s, index, steps)
  else clearGroup(s, index, steps)

  steps.push(fall(s))
  if (s.goals.every((g) => g.left === 0)) s.status = 'won'
  else if (s.movesLeft === 0) s.status = 'lost'
  else {
    const shuffled = shuffleIfStuck(s)
    if (shuffled) steps.push(shuffled)
  }
  return steps
}

/** Breaks the ice around an animal and counts it towards the goals. */
function thaw(s: State, i: number): Tile {
  const { id, type, color } = s.cells[i]!
  const tile: Tile = { id, type, color }
  s.cells[i] = tile
  const goal = s.goals.find((g) => g.target === 'ice')
  if (goal && goal.left > 0) goal.left--
  return tile
}

/** Empties a cell and counts it towards the goals. */
function remove(s: State, i: number): Tile {
  const tile = s.cells[i]!
  s.cells[i] = null
  const target = tile.type === 'crate' ? 'crate' : tile.type === 'animal' ? tile.color : null
  const goal = s.goals.find((g) => g.target === target)
  if (goal && goal.left > 0) goal.left--
  return tile
}

function clearGroup(s: State, index: number, steps: Step[]) {
  const group = groupAt(s, index)
  const color = s.cells[index]!.color
  const crates = new Set<number>()
  for (const i of group) for (const n of neighbors(s, i)) if (s.cells[n]?.type === 'crate') crates.add(n)

  const step: Step = { type: 'clear', tiles: [], thawed: [], blasts: [] }
  const cleared = clearedFrom(s, group)
  for (const i of group) {
    if (s.cells[i]!.frozen) step.thawed.push({ id: thaw(s, i).id, index: i, tick: 0 })
    else step.tiles.push({ id: remove(s, i).id, index: i, tick: 0 })
  }
  for (const i of crates) step.tiles.push({ id: remove(s, i).id, index: i, tick: 1 })

  const booster = boosterFor(cleared.length)
  if (booster) {
    const type = booster === 'rocket' ? randomRocket(s) : booster
    const tile = newTile(s, type, color)
    const at = cleared[0] // the tapped cell, or the nearest one that wasn't frozen
    s.cells[at] = tile
    step.created = { index: at, tile: { ...tile } }
  }
  steps.push(step)
}

const randomRocket = (s: State) => (randomInt(s, 2) ? 'rocketH' : 'rocketV')

function fireBoosters(s: State, index: number, steps: Step[]) {
  const step: Extract<Step, { type: 'clear' }> = { type: 'clear', tiles: [], thawed: [], blasts: [] }
  const queue: (Blast & { color: number })[] = []

  const thawed = new Set<number>()
  /** Ice takes the blast for its animal, and protects it for the rest of the move. */
  const shielded = (i: number, tick: number) => {
    if (thawed.has(i)) return true
    if (!s.cells[i]?.frozen) return false
    thawed.add(i)
    step.thawed.push({ id: thaw(s, i).id, index: i, tick })
    return true
  }
  const hit = (i: number, tick: number) => {
    if (!s.cells[i] || shielded(i, tick)) return
    const tile = remove(s, i)
    step.tiles.push({ id: tile.id, index: i, tick })
    if (tile.type !== 'animal' && tile.type !== 'crate') queue.push({ type: tile.type, index: i, tick: tick + 1, color: tile.color })
  }
  const X = index % s.width
  const Y = (index - X) / s.width
  const line = (type: 'rocketH' | 'rocketV', x: number, y: number, tick: number) => {
    if (x < 0 || y < 0 || x >= s.width || y >= s.height) return
    step.blasts.push({ type, index: y * s.width + x, tick })
    if (type === 'rocketH') for (let k = 0; k < s.width; k++) hit(y * s.width + k, tick + Math.abs(k - x))
    else for (let k = 0; k < s.height; k++) hit(k * s.width + x, tick + Math.abs(k - y))
  }
  const square = (x: number, y: number, radius: number, tick: number) => {
    step.blasts.push({ type: 'bomb', index: y * s.width + x, tick })
    for (let yy = Math.max(0, y - radius); yy <= Math.min(s.height - 1, y + radius); yy++)
      for (let xx = Math.max(0, x - radius); xx <= Math.min(s.width - 1, x + radius); xx++)
        hit(yy * s.width + xx, tick + Math.max(Math.abs(xx - x), Math.abs(yy - y)))
  }

  const group = groupAt(s, index)
  if (group.length === 1) hit(index, 0)
  else {
    // Touching boosters merge: the strongest two decide what happens.
    const merged = group.map((i) => {
      const tile = remove(s, i)
      step.tiles.push({ id: tile.id, index: i, tick: 0 })
      return tile
    })
    const discos = merged.filter((t) => t.type === 'disco')
    const bombs = merged.filter((t) => t.type === 'bomb')
    const rockets = merged.length - discos.length - bombs.length

    if (discos.length >= 2) {
      step.blasts.push({ type: 'disco', index, tick: 1 })
      for (let i = 0; i < s.cells.length; i++) {
        const x = i % s.width
        const tick = 1 + Math.max(Math.abs(x - X), Math.abs((i - x) / s.width - Y))
        if (s.cells[i] && !shielded(i, tick)) step.tiles.push({ id: remove(s, i).id, index: i, tick })
      }
    } else if (discos.length === 1) {
      // Every animal of the disco's colour turns into the other booster, then they all go off.
      const targets: number[] = []
      s.cells.forEach((t, i) => {
        if (t?.type === 'animal' && t.color === discos[0].color && !shielded(i, 1)) targets.push(i)
      })
      const changed = targets.map((i) => {
        const old = remove(s, i) // counts towards the goal
        const tile: Tile = { ...old, type: bombs.length ? 'bomb' : randomRocket(s) }
        s.cells[i] = tile
        return { index: i, tile: { ...tile } }
      })
      steps.push({ type: 'transform', tiles: changed })
      step.blasts.push({ type: 'disco', index, tick: 0 })
      targets.forEach((i, k) => hit(i, 1 + k))
    } else if (bombs.length >= 2) square(X, Y, 2, 1)
    else if (bombs.length === 1 && rockets) {
      for (let d = -1; d <= 1; d++) {
        line('rocketH', X, Y + d, 1)
        line('rocketV', X + d, Y, 1)
      }
    } else {
      line('rocketH', X, Y, 1)
      line('rocketV', X, Y, 1)
    }
  }

  for (let k = 0; k < queue.length; k++) {
    const { type, index: i, tick, color } = queue[k]
    const x = i % s.width
    const y = (i - x) / s.width
    if (type === 'bomb') square(x, y, 1, tick)
    else if (type === 'disco') {
      step.blasts.push({ type, index: i, tick })
      s.cells.forEach((t, j) => t?.type === 'animal' && t.color === color && hit(j, tick + 1))
    } else line(type, x, y, tick)
  }
  steps.push(step)
}

/**
 * Drops everything into the gaps and refills each column from its own top.
 * Crates stay put and shelter what is below. Tiles pass behind holes.
 */
function fall(s: State): Step {
  const step: Extract<Step, { type: 'fall' }> = { type: 'fall', moves: [], spawns: [] }
  const holes = new Set(s.holes)
  for (let x = 0; x < s.width; x++) {
    const column: number[] = [] // the cells of this column that exist, from the bottom
    for (let i = x; i < s.cells.length; i += s.width) if (!holes.has(i)) column.push(i)
    if (!column.length) continue

    let free = 0
    column.forEach((index, k) => {
      const tile = s.cells[index]
      if (!tile) return
      if (tile.type === 'crate') free = k
      else if (free !== k) {
        s.cells[index] = null
        s.cells[column[free]] = tile
        step.moves.push({ id: tile.id, index: column[free] })
      }
      free++
    })
    const top = (column[column.length - 1] - x) / s.width
    for (let k = free; k < column.length; k++) {
      const tile = newTile(s, 'animal', randomInt(s, s.colors))
      s.cells[column[k]] = tile
      step.spawns.push({ tile: { ...tile }, index: column[k], fromY: top + 1 + k - free })
    }
  }
  return step
}
function shuffleIfStuck(s: State): Step | null {
  const stuck = () => !s.cells.some((_, i) => canTap(s, i))
  if (!stuck()) return null
  const spots: number[] = []
  s.cells.forEach((t, i) => t?.type === 'animal' && !t.frozen && spots.push(i))
  for (let attempt = 0; attempt < 50 && stuck(); attempt++) {
    for (let k = spots.length - 1; k > 0; k--) {
      const j = randomInt(s, k + 1)
      const a = spots[k]
      const b = spots[j]
      ;[s.cells[a], s.cells[b]] = [s.cells[b], s.cells[a]]
    }
  }
  return { type: 'shuffle', tiles: spots.map((i) => ({ id: s.cells[i]!.id, index: i })) }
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
