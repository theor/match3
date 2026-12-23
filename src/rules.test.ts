import { describe, expect, it } from 'vitest'
import {
  LEVEL_COUNT, applyMove, canTap, createGame, decodeReplay, encodeReplay, hashState, runReplay,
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

  it('drops tiles behind holes and refills each column from its own top', () => {
    const s = boardFrom('ccf', 'ffp', 'rrb')
    const [behind, short] = [s.cells[6]!.id, s.cells[4]!.id]
    s.holes = [3, 7] // a gap in the first column, and the top of the second
    s.cells[3] = s.cells[7] = null
    const steps = applyMove(s, 0)!
    expect(s.cells[0]!.id).toBe(behind)
    expect(s.cells[1]!.id).toBe(short)
    expect(s.cells[3]).toBeNull()
    expect(s.cells[7]).toBeNull()
    const fall = steps.find((st) => st.type === 'fall')!
    expect(fall.spawns.map(({ index, fromY }) => [index, fromY])).toEqual([[6, 3], [4, 2]])
  })

  describe('ice', () => {
    const freeze = (s: State, ...cells: number[]) => {
      for (const i of cells) s.cells[i]!.frozen = true
      s.goals = [{ target: 'ice', left: cells.length }, { target: 0, left: 9 }]
      return s
    }

    it('thaws on the first blast and clears on the second', () => {
      const s = freeze(boardFrom('cfp', 'rrr'), 1)
      const id = s.cells[1]!.id
      expect(clearedBy(s, 0)).toEqual([0, 2])
      expect(s.cells[1]).toEqual({ id, type: 'animal', color: 0 })
      expect(s.goals.map((g) => g.left)).toEqual([0, 7])

      s.cells[0] = { id: 999, type: 'animal', color: 0 }
      expect(clearedBy(s, 0)).toContain(1)
    })

    it('falls with its ice still on', () => {
      const s = freeze(boardFrom('fcp', 'bpc', 'rrf'), 3)
      const [ice, above] = [s.cells[3]!, s.cells[6]!]
      applyMove(s, 0)
      expect(s.cells[0]).toBe(ice)
      expect(s.cells[0]!.frozen).toBe(true)
      expect(s.cells[3]).toBe(above)
      expect(s.goals[0].left).toBe(1)
    })

    it('thaws only once in a move, however many blasts arrive', () => {
      const s = freeze(boardFrom('cfpc', 'fpcf', 'BBcf'), 5)
      const id = s.cells[5]!.id
      expect(clearedBy(s, 0)).not.toContain(5)
      expect(s.cells.some((t) => t?.id === id && !t.frozen)).toBe(true)

      const all = freeze(boardFrom('cfpc', 'fpcf', 'DDcf'), 5, 10)
      expect(clearedBy(all, 0)).toHaveLength(10)
    })

    it('counts only cleared animals towards a booster, and puts it on a cleared cell', () => {
      const four = freeze(boardFrom('rrrrrc'), 2)
      expect(applyMove(four, 0)![0]).not.toHaveProperty('created')
      const five = freeze(boardFrom('rrrrrrc'), 0)
      expect(applyMove(five, 0)![0]).toMatchObject({ created: { index: 1 } })
    })

    it('thaws a frozen target instead of turning it into a booster', () => {
      const s = freeze(boardFrom('rfpc', 'fpcr', 'DBcf'), 7)
      const steps = applyMove(s, 0)!
      expect(steps[0]).toMatchObject({ type: 'transform', tiles: [{ index: 8 }] })
      expect(steps[1]).toMatchObject({ type: 'clear', thawed: [{ index: 7 }] })
    })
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
    for (let level = 1; level <= LEVEL_COUNT; level++) {
      const s = createGame(level, level * 1234567)
      const moves: number[] = []
      while (s.status === 'playing') {
        const able = s.cells.flatMap((_, i) => (canTap(s, i) ? [i] : []))
        moves.push(able[(moves.length * 7919) % able.length])
        applyMove(s, moves[moves.length - 1])
      }
      const code = encodeReplay({ level, seed: s.seed, moves })
      expect(runReplay(decodeReplay(code))).toEqual(s)
    }
  })

  // If this fails, old replay codes no longer work: bump RULES_VERSION and record a new one.
  it('have not changed since they were recorded', () => {
    expect(hashState(runReplay(decodeReplay('1-2-16-0g180g1t0g0e061s0k1g1g1n1u060c0b')))).toBe('c161c0b7')
  })

  it('refuse bad codes and impossible moves', () => {
    expect(() => decodeReplay('hello')).toThrow()
    expect(() => decodeReplay('999-1-1-00')).toThrow()
    expect(() => runReplay({ level: 1, seed: 1, moves: [500] })).toThrow()
  })
})
