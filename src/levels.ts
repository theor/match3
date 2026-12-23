import type { Goal } from './rules'

export type LevelDef = {
  width: number
  height: number
  /** How many kinds of animal appear, in the order below. */
  colors: number
  moves: number
  goals: Goal[]
  crates: number[]
}

export const RED_PANDA = 0
export const CAT = 1
export const FROG = 2
export const PENGUIN = 3
export const BUNNY = 4

/** '#' is a crate. The last line is the bottom row; rows above the drawing have none. */
function crates(...lines: string[]): number[] {
  const out: number[] = []
  lines.reverse().forEach((line, y) => [...line].forEach((ch, x) => ch === '#' && out.push(y * line.length + x)))
  return out
}

const level = (colors: number, moves: number, goals: [Goal['target'], number][], crateCells: number[] = []): LevelDef => ({
  width: 8,
  height: 9,
  colors,
  moves,
  goals: goals.map(([target, left]) => ({ target, left })),
  crates: crateCells,
})

export const LEVELS: LevelDef[] = [
  level(4, 16, [[RED_PANDA, 20], [CAT, 20]]),
  level(4, 18, [['crate', 8], [FROG, 20]], crates('########')),
  level(5, 24, [[PENGUIN, 25], [BUNNY, 25]]),
  level(5, 24, [['crate', 16]], crates('########', '########')),
  level(5, 26, [['crate', 12], [RED_PANDA, 25]], crates('##....##', '##....##', '##....##')),
  level(5, 28, [['crate', 24], [CAT, 20]], crates('########', '########', '########')),
]
