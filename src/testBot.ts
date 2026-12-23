import { applyMove, canTap, createGame, groupAt, type State } from './rules'

/** Enough of a copy to try a move on: tiles themselves never change. */
const copyOf = (s: State): State => ({ ...s, cells: [...s.cells], goals: s.goals.map((g) => ({ ...g })) })

/** Greedy player: prefers boosters, crates and goal animals. */
export function playBot(level: number, seed: number) {
  const s = createGame(level, seed)
  const moves: number[] = []
  while (s.status === 'playing') {
    let best = -1
    let bestScore = -1
    for (let i = 0; i < s.cells.length; i++) {
      if (!canTap(s, i)) continue
      const copy = copyOf(s)
      applyMove(copy, i)
      const left = (g: State) => g.goals.reduce((sum, x) => sum + x.left * (typeof x.target === 'string' ? 3 : 1), 0)
      const score = (left(s) - left(copy)) * 3 + groupAt(s, i).length
      if (score > bestScore) [best, bestScore] = [i, score]
    }
    if (best < 0) throw new Error(`Level ${level}, seed ${seed}: no move left after ${moves.length} moves`)
    applyMove(s, best)
    moves.push(best)
  }
  return { s, moves }
}
