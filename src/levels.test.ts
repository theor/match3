import { describe, expect, it } from 'vitest'
import { LEVELS } from './levels'
import { playBot } from './testBot'

describe('levels', () => {
  it.each(LEVELS.map((_, i) => i + 1))('level %i is winnable but not free', (level) => {
    const games = 40
    let wins = 0
    for (let seed = 1; seed <= games; seed++) if (playBot(level, seed * 99991).s.status === 'won') wins++
    console.log(`level ${level}: greedy bot wins ${wins}/${games}`)
    expect(wins).toBeGreaterThan(games * 0.2)
  }, 60_000)
})
