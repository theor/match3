import { LEVEL_COUNT } from './rules'

// What the game remembers on this device.

export type Save = {
  /** The best result of each level, from 1 to 3. 0 means not finished yet. */
  stars: number[]
  /** The replay code of a board that isn't finished, if there is one. */
  board: string | null
}

const KEY = 'animal-blast'

/** Reads saved text. Anything broken or missing starts afresh, and levels can be added or removed. */
export function readSave(text: string | null): Save {
  let data: { stars?: unknown; board?: unknown } | null = null
  try {
    data = JSON.parse(text ?? 'null')
  } catch {
    // start afresh
  }
  const stars: unknown[] = Array.isArray(data?.stars) ? data.stars : []
  return {
    stars: Array.from({ length: LEVEL_COUNT }, (_, i) => ([1, 2, 3].includes(stars[i] as number) ? (stars[i] as number) : 0)),
    board: typeof data?.board === 'string' ? data.board : null,
  }
}

export function load(): Save {
  try {
    return readSave(localStorage.getItem(KEY))
  } catch {
    return readSave(null) // storage is blocked
  }
}

export function store(save: Save) {
  try {
    localStorage.setItem(KEY, JSON.stringify(save))
  } catch {
    // Storage is full or blocked: the game goes on, it just won't be remembered.
  }
}

/** The furthest level that can be played: the first one not finished yet. */
export function furthest(save: Save): number {
  const open = save.stars.indexOf(0)
  return open < 0 ? LEVEL_COUNT : open + 1
}

/** Stars for a win, by the share of the moves that was left over. */
export function starsFor(movesLeft: number, movesUsed: number): number {
  const share = movesLeft / (movesLeft + movesUsed)
  return share >= 0.25 ? 3 : share >= 0.1 ? 2 : 1
}
