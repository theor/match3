import { describe, expect, it } from 'vitest'
import { LEVELS } from './levels'
import { playBot } from './testBot'
import {
  applyMove, canTap, createGame, decodeReplay, encodeReplay, hashState, runReplay,
  type State, type Tile,
} from './rules'

/** r c f p b: animals. H V: rockets. B: bomb. D: red panda disco. #: crate. Last line is the bottom row. */
function boardFrom(...lines: string[]): State {
  const s = createGame(1, 1)
  s.width = lines[0].length
  s.height = lines.length
  s.colors = 5
  s.goals = [{ target: 'crate', left: 99 }]
  const types: Record<string, Tile['type']> = { H: 'rocketH', V: 'rocketV', B: 'bomb', D: 'disco', '#': 'crate' }
  s.cells = [...lines].reverse().flatMap((line) =>
    [...line].map((ch) => ({ id: s.nextId++, type: types[ch] ?? 'animal', color: Math.max(0, 'rcfpb'.indexOf(ch)) })),
  )
  return s
}

const clearedBy = (s: State, index: number) =>
  applyMove(s, index)!
    .flatMap((st) => (st.type === 'clear' ? st.tiles.map((t) => t.index) : []))
    .sort((a, b) => a - b)

describe('rules', () => {
  it('clears a pair, ignores a single, and refills the board', () => {
    const s = boardFrom('rcf', 'rfc')
    expect(applyMove(s, 1)).toBeNull()
    const before = s.movesLeft
    expect(clearedBy(s, 0)).toEqual([0, 3])
    expect(s.movesLeft).toBe(before - 1)
    expect(s.cells.every(Boolean)).toBe(true)
  })

  it.each([[4, 'animal'], [5, 'rocket'], [6, 'rocket'], [7, 'bomb'], [8, 'bomb'], [9, 'disco']])(
    'a group of %i leaves: %s', (n, type) => {
      const s = boardFrom('r'.repeat(n) + 'c')
      applyMove(s, 0)
      expect(s.cells[0]!.type).toContain(type)
    },
  )

  it('fires each booster', () => {
    const rows = ['cfpcf', 'fpcfp', 'pcXpc', 'cfpcf', 'fpcfp']
    const board = (ch: string) => boardFrom(...rows.map((r) => r.replace('X', ch)))
    expect(clearedBy(board('H'), 12)).toEqual([10, 11, 12, 13, 14])
    expect(clearedBy(board('V'), 12)).toEqual([2, 7, 12, 17, 22])
    expect(clearedBy(board('B'), 12)).toEqual([6, 7, 8, 11, 12, 13, 16, 17, 18])
    expect(clearedBy(boardFrom('rcf', 'cDr', 'rfc'), 4)).toEqual([0, 4, 5, 6])
  })

  it('chains boosters and merges touching ones', () => {
    expect(clearedBy(boardFrom('cfp', 'fpc', 'HcV'), 0)).toEqual([0, 1, 2, 5, 8])
    expect(clearedBy(boardFrom('cfp', 'fpc', 'HVc'), 0)).toEqual([0, 1, 2, 3, 6])
    expect(clearedBy(boardFrom('cfpc', 'fpcf', 'DDcf'), 0)).toHaveLength(12)
    const steps = applyMove(boardFrom('rfpc', 'fpcr', 'DBcf'), 0)!
    expect(steps[0]).toMatchObject({ type: 'transform', tiles: [{ tile: { type: 'bomb' } }, { tile: { type: 'bomb' } }] })
  })

  it('breaks crates next to a match, and keeps other crates in place', () => {
    const s = boardFrom('cfp', '#fc', 'rr#')
    expect(clearedBy(s, 0)).toEqual([0, 1, 2, 3])
    const t = boardFrom('fcp', '#pc', 'crr')
    applyMove(t, 1)
    expect(t.cells[3]!.type).toBe('crate')
    expect(t.goals[0].left).toBe(99)
  })

  it('shuffles when nothing can be tapped', () => {
    const s = boardFrom('rrcf', 'cfcf', 'fcfc')
    for (let seed = 0; seed < 200; seed++) {
      const copy = structuredClone(s)
      copy.rng = seed
      applyMove(copy, 8)
      expect(copy.cells.some((_, i) => canTap(copy, i))).toBe(true)
    }
  })
})

describe('replays', () => {
  it('rebuild the exact same state from level, seed and moves', () => {
    for (let level = 1; level <= LEVELS.length; level++) {
      const { s, moves } = playBot(level, level * 1234567)
      const code = encodeReplay({ level, seed: s.seed, moves })
      expect(runReplay(decodeReplay(code))).toEqual(s)
    }
  })

  // If this fails, old replay codes no longer work: bump RULES_VERSION, then update it with `npx vitest run -u`.
  it('have not changed since they were recorded', () => {
    const { s, moves } = playBot(2, 42)
    expect([encodeReplay({ level: 2, seed: 42, moves }), hashState(s)]).toMatchInlineSnapshot(`
      [
        "1-2-16-0g180g1t0g0e061s0k1g1g1n1u060c0b",
        "c161c0b7",
      ]
    `)
  })

  it('refuse bad codes and impossible moves', () => {
    expect(() => decodeReplay('hello')).toThrow()
    expect(() => decodeReplay('999-1-1-00')).toThrow()
    expect(() => runReplay({ level: 1, seed: 1, moves: [500] })).toThrow()
  })
})
