import { expect, it } from 'vitest'
import { FACE_COLORS, TILE_COLORS } from './animals'

const channels = (c: number) => [c >> 16, (c >> 8) & 255, c & 255]

it.each(TILE_COLORS.map((tile, i) => [i, tile, FACE_COLORS[i]]))('animal %i has a face unlike its tile', (_, tile, face) => {
  const a = channels(tile)
  const b = channels(face)
  // The old red panda, rust on red, scored 87 and was hard to see.
  expect(Math.hypot(...a.map((v, k) => v - b[k]))).toBeGreaterThan(110)
})
