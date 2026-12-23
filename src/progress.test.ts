import { describe, expect, it } from 'vitest'
import { furthest, readSave, starsFor } from './progress'
import { LEVEL_COUNT } from './rules'

describe('progress', () => {
  it('starts afresh when nothing usable is saved', () => {
    for (const text of [null, '', '{oops', '7', '[]', '{"stars":"no","board":5}']) {
      expect(readSave(text)).toEqual({ stars: Array(LEVEL_COUNT).fill(0), board: null })
    }
  })

  it('keeps good results, drops broken ones, and fits the number of levels', () => {
    const save = readSave(JSON.stringify({ stars: [3, 9, 'x', 1, ...Array(100).fill(2)], board: '1-2-16-0g' }))
    expect(save.stars.slice(0, 5)).toEqual([3, 0, 0, 1, 2])
    expect(save.stars).toHaveLength(LEVEL_COUNT)
    expect(save.board).toBe('1-2-16-0g')
  })

  it('unlocks one level after the finished ones, and stops at the last', () => {
    expect(furthest(readSave(null))).toBe(1)
    expect(furthest(readSave('{"stars":[1,3]}'))).toBe(3)
    expect(furthest(readSave('{"stars":[1,0,3]}'))).toBe(2)
    expect(furthest({ stars: Array(LEVEL_COUNT).fill(1), board: null })).toBe(LEVEL_COUNT)
  })

  it('gives 1 to 3 stars by the share of moves left', () => {
    expect([[0, 20], [1, 19], [2, 18], [4, 16], [5, 15], [12, 8]].map(([left, used]) => starsFor(left, used))).toEqual([1, 1, 2, 2, 3, 3])
  })
})
