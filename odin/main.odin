// A first look at Odin: a window and a grid of tiles.
//
//   odin run odin -out:odin/tiles.exe

package tiles

import "core:math/rand"
import rl "vendor:raylib"

WIDTH :: 8
HEIGHT :: 9
CELL :: 64
MARGIN :: 24

// The same as TILE_COLORS in src/animals.ts
COLORS := [5]rl.Color {
	{0xff, 0xc5, 0x31, 255},
	{0xff, 0x9f, 0xce, 255},
	{0x35, 0xb5, 0x58, 255},
	{0x2f, 0x97, 0xf5, 255},
	{0x9b, 0x5c, 0xf0, 255},
}

main :: proc() {
	tiles: [HEIGHT][WIDTH]rl.Color
	for &row in tiles do for &tile in row do tile = rand.choice(COLORS[:])

	rl.SetConfigFlags({.MSAA_4X_HINT, .VSYNC_HINT})
	rl.InitWindow(WIDTH * CELL + 2 * MARGIN, HEIGHT * CELL + 2 * MARGIN, "Animal Blast in Odin")
	defer rl.CloseWindow()

	for !rl.WindowShouldClose() {
		rl.BeginDrawing()
		defer rl.EndDrawing()
		rl.ClearBackground({0x4b, 0x3a, 0x78, 255})
		for row, y in tiles do for tile, x in row {
			rl.DrawRectangleRounded({f32(MARGIN + x * CELL + 2), f32(MARGIN + y * CELL + 2), CELL - 4, CELL - 4}, 0.3, 8, tile)
		}
	}
}