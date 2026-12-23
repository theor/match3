import type { Goal } from './rules'

export type LevelDef = {
  width: number
  height: number
  /** How many kinds of animal appear, in the order below. */
  colors: number
  moves: number
  goals: Goal[]
  crates: number[]
  /** Cells that are not part of the board. */
  holes: number[]
  /** Cells whose animal starts in ice. */
  frozen: number[]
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
  holes: [],
  frozen: [],
})

/** A level with a shape of its own. '.' is an animal, '*' a frozen one, '#' a crate, '_' a hole; the last line is the bottom row. */
function shaped(colors: number, moves: number, goals: [Goal['target'], number][], ...lines: string[]): LevelDef {
  const width = lines[0].length
  if (lines.some((line) => line.length !== width)) throw new Error('Every row of a level needs the same length')
  const cells = [...lines].reverse().join('')
  const find = (ch: string) => [...cells].flatMap((c, i) => (c === ch ? [i] : []))
  const crateCells = find('#')
  const frozen = find('*')
  const all: Goal[] = goals.map(([target, left]) => ({ target, left }))
  if (frozen.length) all.unshift({ target: 'ice', left: frozen.length })
  if (crateCells.length) all.unshift({ target: 'crate', left: crateCells.length })
  return {
    width,
    height: lines.length,
    colors,
    moves,
    goals: all,
    crates: crateCells,
    holes: find('_'),
    frozen,
  }
}

export const LEVELS: LevelDef[] = [
  level(4, 16, [[RED_PANDA, 20], [CAT, 20]]),
  level(4, 18, [['crate', 8], [FROG, 20]], crates('########')),
  level(5, 24, [[PENGUIN, 25], [BUNNY, 25]]),
  level(5, 24, [['crate', 16]], crates('########', '########')),
  level(5, 26, [['crate', 12], [RED_PANDA, 25]], crates('##....##', '##....##', '##....##')),
  level(5, 28, [['crate', 24], [CAT, 20]], crates('########', '########', '########')),

  // Octagon, with a crate cross in the middle
  shaped(5, 19, [[BUNNY, 20]],
    '__.....__',
    '_......._',
    '....#....',
    '....#....',
    '..#####..',
    '....#....',
    '....#....',
    '_......._',
    '__.....__'),
  // Ring: the crates on top of the hole hold back everything below it
  shaped(5, 28, [],
    '.........',
    '.........',
    '..#####..',
    '..#___#..',
    '..#___#..',
    '..#___#..',
    '..#####..',
    '.........',
    '.........'),
  // Hourglass
  shaped(5, 25, [[CAT, 20], [PENGUIN, 20]],
    '.........',
    '.........',
    '_......._',
    '__.....__',
    '__#####__',
    '_......._',
    '.........',
    '.........'),
  // Two islands and a crate bridge
  shaped(5, 23, [[FROG, 20]],
    '...___...',
    '...___...',
    '....#....',
    '...###...',
    '...###...',
    '....#....',
    '...___...',
    '...___...'),
  // Windows
  shaped(5, 21, [[RED_PANDA, 20]],
    '.........',
    '._.._.._.',
    '.........',
    '.##.#.##.',
    '.........',
    '._.._.._.',
    '.........',
    '.##.#.##.',
    '.........'),
  // Heart
  shaped(5, 26, [[CAT, 25]],
    '_..._..._',
    '.........',
    '.........',
    '....#....',
    '...###...',
    '_..###.._',
    '__..#..__',
    '___...___',
    '____.____'),
  // Staircase
  shaped(5, 24, [[PENGUIN, 15]],
    '..._____',
    '....____',
    '.....___',
    '.#....__',
    '.##...._',
    '.###....',
    '.####...',
    '.#####..'),
  // Vault: nothing refills the inside until the lid is broken
  shaped(5, 19, [],
    '.........',
    '.........',
    '.........',
    '.#######.',
    '.#.....#.',
    '.#.....#.',
    '.#.....#.',
    '.#######.',
    '.........'),

  // First frost
  shaped(4, 13, [[PENGUIN, 15]],
    '........',
    '........',
    '........',
    '.******.',
    '........',
    '........',
    '........',
    '........'),
  // Icicles
  shaped(5, 24, [[CAT, 20]],
    '.........',
    '.*..*..*.',
    '.*..*..*.',
    '.*..*..*.',
    '.........',
    '.........',
    '.........',
    '.........'),
  // Frozen lake, with crates on the island
  shaped(5, 38, [],
    '_......._',
    '.........',
    '..*****..',
    '.**###**.',
    '.**###**.',
    '..*****..',
    '.........',
    '_......._'),
  // Snowflake
  shaped(4, 26, [],
    '..._._...',
    '.*.....*.',
    '..*...*..',
    '_..***.._',
    '..*****..',
    '_..***.._',
    '..*...*..',
    '.*.....*.',
    '..._*_...'),
]
