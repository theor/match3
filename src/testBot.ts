import { applyMove, canTap, createGame, groupAt, type State } from './rules'

/** Greedy player: prefers boosters, crates and goal animals. */
export function playBot(level: number, seed: number) {
  const s = createGame(level, seed)
  const moves: number[] = []
  while (s.status === 'playing') {
    let best = -1
    let bestScore = -1
    for (let i = 0; i < s.cells.length; i++) {
      if (!canTap(s, i)) continue
      const copy = structuredClone(s)
      applyMove(copy, i)
      const left = (g: State) => g.goals.reduce((sum, x) => sum + x.left * (x.target === 'crate' ? 3 : 1), 0)
      const score = (left(s) - left(copy)) * 3 + groupAt(s, i).length
      if (score > bestScore) [best, bestScore] = [i, score]
    }
    applyMove(s, best)
    moves.push(best)
  }
  return { s, moves }
}
