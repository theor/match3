// The whole game, with no rendering, clock or Math.random.
// Same level + same seed + same moves = same board, always. To keep it that way:
//  - every random choice goes through randomInt(state, n)
//  - integers only, and loops run in a fixed order
//  - bump RULES_VERSION when a change here or in levels.ts would alter old replays

import { LEVELS } from './levels'

export const RULES_VERSION = 1

export type TileType = 'animal' | 'rocketH' | 'rocketV' | 'bomb' | 'disco' | 'crate'
export type Tile = { id: number; type: TileType; color: number }
export type Goal = { target: number | 'crate'; left: number }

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
  for (const index of def.crates) s.cells[index] = newTile(s, 'crate', 0)
  for (let i = 0; i < s.cells.length; i++) s.cells[i] ??= newTile(s, 'animal', randomInt(s, s.colors))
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

  const step: Step = { type: 'clear', tiles: [], blasts: [] }
  for (const i of group) step.tiles.push({ id: remove(s, i).id, index: i, tick: 0 })
  for (const i of crates) step.tiles.push({ id: remove(s, i).id, index: i, tick: 1 })

  const booster = boosterFor(group.length)
  if (booster) {
    const type = booster === 'rocket' ? randomRocket(s) : booster
    const tile = newTile(s, type, color)
    s.cells[index] = tile
    step.created = { index, tile: { ...tile } }
  }
  steps.push(step)
}

const randomRocket = (s: State) => (randomInt(s, 2) ? 'rocketH' : 'rocketV')

function fireBoosters(s: State, index: number, steps: Step[]) {
  const step: Extract<Step, { type: 'clear' }> = { type: 'clear', tiles: [], blasts: [] }
  const queue: (Blast & { color: number })[] = []

  const hit = (i: number, tick: number) => {
    if (!s.cells[i]) return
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
        if (s.cells[i]) step.tiles.push({ id: remove(s, i).id, index: i, tick })
      }
    } else if (discos.length === 1) {
      // Every animal of the disco's colour turns into the other booster, then they all go off.
      const targets: number[] = []
      s.cells.forEach((t, i) => t?.type === 'animal' && t.color === discos[0].color && targets.push(i))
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

/** Drops everything into the gaps and refills from the top. Crates stay put and shelter what is below. */
function fall(s: State): Step {
  const step: Extract<Step, { type: 'fall' }> = { type: 'fall', moves: [], spawns: [] }
  for (let x = 0; x < s.width; x++) {
    let free = 0
    for (let y = 0; y < s.height; y++) {
      const tile = s.cells[y * s.width + x]
      if (!tile) continue
      if (tile.type === 'crate') free = y
      else if (free !== y) {
        s.cells[y * s.width + x] = null
        s.cells[free * s.width + x] = tile
        step.moves.push({ id: tile.id, index: free * s.width + x })
      }
      free++
    }
    for (let y = free; y < s.height; y++) {
      const tile = newTile(s, 'animal', randomInt(s, s.colors))
      const index = y * s.width + x
      s.cells[index] = tile
      step.spawns.push({ tile: { ...tile }, index, fromY: s.height + y - free })
    }
  }
  return step
}

function shuffleIfStuck(s: State): Step | null {
  const stuck = () => !s.cells.some((_, i) => canTap(s, i))
  if (!stuck()) return null
  const spots: number[] = []
  s.cells.forEach((t, i) => t?.type === 'animal' && spots.push(i))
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
