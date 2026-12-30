package game

// Every shape in the game, built once at the start into one vertex and one index buffer.
// The sizes and colours come from src/parts.ts, src/meshes.ts, src/animals.ts, src/ice.ts and src/hints.ts.

import "core:math"

Vertex :: struct {
	pos, normal: [3]f32,
	color:       [4]u8,
}
// Which part of the index buffer to draw.
Mesh :: struct {
	first, count: int,
}
Mesh_Id :: distinct u8
MAX_MESHES :: 128

TILE_COLORS := [5]u32{0xffc531, 0xff9fce, 0x35b558, 0x2f97f5, 0x9b5cf0}
CRATE_COLOR :: 0xb07a45
ICE_COLOR :: 0xc4efff
@(private = "file")
FACE_COLORS := [5]u32{0xc9481c, 0x8a96ae, 0xa6ec6b, 0x1f2f4d, 0xffffff}
@(private = "file")
EYE :: 0x20151a
WHITE :: 0xffffff
@(private = "file")
FRONT :: 0.24 // z of a tile's face
SIDES := [2]f32{-1, 1}
@(private = "file")
PI :: math.PI

vertices: [100_000]Vertex
vertex_count: int
indices: [350_000]u32
index_count: int
meshes: [dynamic; MAX_MESHES]Mesh

// ---------- What there is to draw ----------

shape: struct {
	animal, disco:                    [5]Mesh_Id,
	rocket:                           Mesh_Id, // upright: turn it for the other direction
	bomb, crate, backing:             Mesh_Id,
	ice, ice_box:                     Mesh_Id,
	chick, arrow:                     Mesh_Id, // the arrow is one unit wide and points down
	head, eyes:                       [5]Mesh_Id,
	ears:                             [5][2]Mesh_Id,
	sticker_rocket, sticker_bomb:     Mesh_Id, // one unit wide, for the hints
	sticker_disco:                    Mesh_Id,
	bit, sparkle, ring, chip, sky:    Mesh_Id,
	square, disc, star:               Mesh_Id, // one unit wide; the disc and star have a radius of one

	// The boosters behind feature flags, see flags.odin.
	blowtorch, dynamite, hourglass, gift, egg: Mesh_Id,
	boomerang, tornado, raincloud:             Mesh_Id,
	bees, meteor, genie, rewind:               Mesh_Id,
	paintbrush, parade:                        [5]Mesh_Id, // in the colour they act on
}

Glyph :: struct {
	mesh:  Mesh_Id,
	drawn: bool,
	width: f32,
}
// White letters one unit tall, by character.
glyphs: [128]Glyph

eye_y := [5]f32{0.02, -0.03, 0.18, 0.05, -0.07}
// Where the ears meet the head, and turn. The frog and the penguin have none.
ear_at := [5][2]f32{{0.23, 0.15}, {0.22, 0.08}, {}, {}, {0.12, 0.08}}

build_shapes :: proc() {
	prof("build_shapes")
	for i in 0 ..< 5 {
		shape.animal[i] = begin()
		box(TILE_COLORS[i], 0.94, 0.94, 0.48)
		end()
		shape.disco[i] = begin()
		mirror_ball(TILE_COLORS[i], 0.42)
		end()
		shape.head[i] = begin()
		if i == 1 do fit_cat(0, 0)
		head(i)
		end()
		shape.eyes[i] = begin()
		if i == 1 do fit_cat(0, -eye_y[i])
		else do post.dy = -eye_y[i]
		eyes(i)
		end()
		at := ear_at[i]
		if at.x > 0 do for s, k in SIDES {
			shape.ears[i][k] = begin()
			if i == 1 do fit_cat(-s * at.x, -at.y)
			else do post = {1, -s * at.x, -at.y}
			ear(i, s)
			end()
		}
	}

	shape.rocket = begin()
	cylinder(0xfdfdfd, 0.2, 0.2, 0.44)
	cone(0xff4b4b, 20, {scale = {0.2, 0.22, 0.2}, at = {0, 0.33, 0}})
	cone(0xff4b4b, 20, {scale = {0.2, -0.22, 0.2}, at = {0, -0.33, 0}})
	cylinder(0x2f97f5, 0.215, 0.215, 0.09)
	end()

	shape.bomb = begin()
	sphere(0x3a3550, 24, 16, {scale = 0.36, at = {0, -0.05, 0}})
	cylinder(0x8d87a8, 0.09, 0.11, 0.12, {scale = 1, at = {0, 0.33, 0}})
	sphere(0xffb02e, 10, 8, {scale = 0.075, at = {0.03, 0.43, 0.05}})
	sphere(0xb9b3d6, 10, 8, {scale = {0.08, 0.056, 0.024}, at = {-0.13, 0.1, 0.32}})
	end()

	shape.crate = begin()
	box(CRATE_COLOR, 0.94, 0.94, 0.48)
	for y in ([3]f32{-0.26, 0, 0.26}) do box(0xd09a5e, 0.78, 0.2, 0.1, {scale = 1, at = {0, y, FRONT}})
	box(0x8a5a30, 0.98, 0.13, 0.08, {scale = 1, at = {0, 0, FRONT + 0.06}, turn = PI / 4})
	end()

	shape.chick = begin()
	chick()
	end()
	shape.arrow = begin()
	for s in SIDES do capsule(rgb(WHITE), {s * 0.38, 0.17}, {0, -0.17}, 0.12)
	end()

	shape.ice_box = begin()
	box(0x7cc8f5, 0.94, 0.94, 0.48)
	end()
	shape.ice = begin()
	ice_block()
	end()
	shape.backing = begin()
	round_rect(rgb(0x4b3a78), 1.3, 1.3, 0.3)
	end()

	shape.sticker_rocket = begin()
	sticker_rocket()
	end()
	shape.sticker_bomb = begin()
	sticker_bomb()
	end()
	shape.sticker_disco = begin()
	sticker_disco()
	end()

	shape.bit = begin()
	unlit = true
	box(WHITE, 1, 1, 0.5)
	end()
	shape.chip = begin()
	unlit = true
	sphere(WHITE, 8, 6, {scale = 0.09})
	end()
	shape.sparkle = begin()
	sparkle(0, 0, 0.484, 0.047)
	round_rect(rgb(WHITE), 0.28, 0.28, 0.14)
	end()
	shape.ring = begin()
	band(rgb(WHITE), round_outline(2, 2, 1), round_outline(1.5, 1.5, 0.75))
	end()
	shape.sky = begin()
	quad(rgb(0xc9efd0), rgb(0x8fd3f4), {-0.5, -0.5}, {0.5, -0.5}, {0.5, 0.5}, {-0.5, 0.5})
	end()
	shape.square = begin()
	quad(rgb(WHITE), rgb(WHITE), {-0.5, -0.5}, {0.5, -0.5}, {0.5, 0.5}, {-0.5, 0.5})
	end()
	shape.disc = begin()
	round_rect(rgb(WHITE), 2, 2, 1)
	end()
	shape.star = begin()
	star()
	end()

	shape.blowtorch = begin()
	// A gas bottle, a nozzle and a blue flame blowing sideways.
	cylinder(0xff4b4b, 0.19, 0.19, 0.46, {scale = 1, at = {-0.12, -0.17, 0}})
	sphere(0xff4b4b, 14, 8, {scale = {0.19, 0.08, 0.19}, at = {-0.12, 0.06, 0}})
	cylinder(0x8d87a8, 0.06, 0.06, 0.12, {scale = 1, at = {-0.12, 0.16, 0}})
	cylinder(0x8d87a8, 0.07, 0.07, 0.26, {scale = 1, at = {-0.04, 0.24, 0}, turn = PI / 2})
	cone(0x2f97f5, 16, {scale = {0.11, 0.28, 0.11}, at = {0.23, 0.24, 0}, turn = -PI / 2})
	cone(0xbfefff, 12, {scale = {0.05, 0.16, 0.05}, at = {0.17, 0.24, 0.1}, turn = -PI / 2})
	end()

	shape.dynamite = begin()
	for x in ([3]f32{-0.16, 0, 0.16}) do cylinder(0xff4b4b, 0.1, 0.1, 0.5, {scale = 1, at = {x, -0.1, 0}})
	cylinder(0x3a3550, 0.08, 0.08, 0.56, {scale = 1, at = {0, -0.1, 0.12}, turn = PI / 2})
	capsule(rgb(0xd09a5e), {0, 0.14}, {0.12, 0.3}, 0.022)
	sphere(0xffb02e, 10, 8, {scale = {0.05, 0.06, 0.05}, at = {0.14, 0.34, 0.06}})
	end()

	shape.hourglass = begin()
	cylinder(0x8a5a30, 0.3, 0.3, 0.09, {scale = 1, at = {0, 0.42, 0}})
	cylinder(0x8a5a30, 0.3, 0.3, 0.09, {scale = 1, at = {0, -0.42, 0}})
	cone(0xcfeaf8, 16, {scale = {0.26, 0.3, 0.26}, at = {0, 0.24, 0}, turn = PI})
	cone(0xcfeaf8, 16, {scale = {0.26, 0.3, 0.26}, at = {0, -0.24, 0}})
	sphere(0xffc531, 10, 8, {scale = {0.19, 0.07, 0.1}, at = {0, -0.34, 0.16}})
	cylinder(0xffc531, 0.016, 0.016, 0.2, {scale = 1, at = {0, 0.02, 0}})
	end()

	shape.gift = begin()
	box(0xff6f91, 0.58, 0.58, 0.46)
	box(0xffe75e, 0.13, 0.62, 0.5)
	box(0xffe75e, 0.62, 0.13, 0.5)
	sphere(0xffe75e, 10, 8, {scale = {0.09, 0.07, 0.09}, at = {-0.09, 0.35, 0}})
	sphere(0xffe75e, 10, 8, {scale = {0.09, 0.07, 0.09}, at = {0.09, 0.35, 0}})
	sphere(0xffe75e, 8, 6, {scale = {0.05, 0.05, 0.05}, at = {0, 0.33, 0}})
	end()

	shape.egg = begin()
	sphere(0xfff6e8, 16, 12, {scale = {0.29, 0.37, 0.29}})
	sphere(0xff9fce, 8, 6, {scale = {0.07, 0.07, 0.03}, at = {-0.11, 0.12, 0.26}})
	sphere(0xff9fce, 8, 6, {scale = {0.06, 0.06, 0.03}, at = {0.13, -0.04, 0.25}})
	sphere(0xff9fce, 8, 6, {scale = {0.05, 0.05, 0.025}, at = {0.02, -0.19, 0.24}})
	end()

	shape.boomerang = begin()
	// Bent and leaning, with striped ends, so it isn't the arrow under a chick.
	capsule(rgb(0x2bc4a8), {-0.24, -0.32}, {-0.2, 0.18}, 0.11)
	capsule(rgb(0x2bc4a8), {-0.2, 0.18}, {0.3, 0.24}, 0.11)
	capsule(rgb(WHITE), {-0.34, -0.18}, {-0.13, -0.2}, 0.028)
	capsule(rgb(WHITE), {0.15, 0.34}, {0.18, 0.12}, 0.028)
	end()

	shape.tornado = begin()
	sphere(0x9fc8f0, 14, 8, {scale = {0.4, 0.09, 0.4}, at = {0, 0.32, 0}})
	sphere(0x8ab8e0, 14, 8, {scale = {0.3, 0.08, 0.3}, at = {0.07, 0.12, 0}})
	sphere(0x76a8d0, 14, 8, {scale = {0.2, 0.07, 0.2}, at = {-0.05, -0.08, 0}})
	sphere(0x6298c0, 14, 8, {scale = {0.1, 0.06, 0.1}, at = {0.03, -0.28, 0}})
	end()

	for color, i in TILE_COLORS {
		shape.paintbrush[i] = begin()
		capsule(rgb(0xd09a5e), {0, -0.34}, {0, 0.0}, 0.06)
		cylinder(0xc9c9d4, 0.08, 0.08, 0.14, {scale = 1, at = {0, 0.06, 0}})
		cone(color, 14, {scale = {0.09, 0.2, 0.09}, at = {0, 0.22, 0}})
		sphere(color, 8, 6, {scale = {0.05, 0.06, 0.05}, at = {0.09, 0.16, 0.06}})
		end()
	}

	shape.raincloud = begin()
	sphere(WHITE, 12, 8, {scale = {0.19, 0.17, 0.17}, at = {-0.15, 0.18, 0}})
	sphere(WHITE, 12, 8, {scale = {0.23, 0.2, 0.2}, at = {0.06, 0.22, 0}})
	sphere(WHITE, 12, 8, {scale = {0.15, 0.14, 0.14}, at = {0.24, 0.14, 0}})
	sphere(0x4cc3ff, 8, 6, {scale = {0.05, 0.08, 0.05}, at = {-0.17, -0.1, 0}})
	sphere(0x4cc3ff, 8, 6, {scale = {0.05, 0.08, 0.05}, at = {0.02, -0.22, 0}})
	sphere(0x4cc3ff, 8, 6, {scale = {0.05, 0.08, 0.05}, at = {0.21, -0.1, 0}})
	end()

	shape.bees = begin()
	bee :: proc(x, y, z, k: f32) {
		sphere(0xffc531, 14, 10, {scale = {0.24 * k, 0.19 * k, 0.19 * k}, at = {x, y, z}})
		box(0x3a3550, 0.055 * k, 0.36 * k, 0.34 * k, {scale = 1, at = {x - 0.07 * k, y, z}})
		box(0x3a3550, 0.055 * k, 0.3 * k, 0.34 * k, {scale = 1, at = {x + 0.07 * k, y, z}})
		sphere(0x3a3550, 10, 8, {scale = 0.13 * k, at = {x - 0.21 * k, y + 0.02 * k, z}})
		sphere(WHITE, 8, 6, {scale = 0.035 * k, at = {x - 0.25 * k, y + 0.05 * k, z + 0.13 * k}})
		sphere(0xeef2ff, 10, 8, {scale = {0.09 * k, 0.15 * k, 0.05 * k}, at = {x - 0.02 * k, y + 0.24 * k, z}, turn = 0.4})
		sphere(0xeef2ff, 10, 8, {scale = {0.09 * k, 0.15 * k, 0.05 * k}, at = {x + 0.12 * k, y + 0.22 * k, z}, turn = -0.5})
	}
	bee(-0.06, 0.08, 0, 1)
	bee(0.22, -0.24, 0.05, 0.6) // a smaller one behind, for the swarm
	end()

	shape.meteor = begin()
	// A trail that thins out up and to the left of the rock.
	sphere(0xff6a2b, 12, 8, {scale = {0.22, 0.22, 0.14}, at = {0.03, -0.05, -0.1}})
	sphere(0xff8a1f, 12, 8, {scale = {0.16, 0.16, 0.1}, at = {-0.11, 0.1, -0.1}})
	sphere(0xffc531, 10, 8, {scale = {0.11, 0.11, 0.08}, at = {-0.22, 0.22, -0.1}})
	sphere(0xfff3b0, 8, 6, {scale = {0.06, 0.06, 0.05}, at = {-0.31, 0.32, -0.1}})
	sphere(0x9a8a7a, 12, 8, {scale = {0.23, 0.23, 0.22}, at = {0.14, -0.16, 0}})
	sphere(0x6a5a4a, 8, 6, {scale = {0.07, 0.07, 0.05}, at = {0.2, -0.1, 0.19}})
	sphere(0x6a5a4a, 8, 6, {scale = {0.045, 0.045, 0.04}, at = {0.07, -0.22, 0.2}})
	end()

	shape.genie = begin()
	sphere(0xffc531, 16, 10, {scale = {0.28, 0.2, 0.22}})
	cylinder(0xffc531, 0.16, 0.2, 0.08, {scale = 1, at = {0, -0.25, 0}})
	cone(0xffc531, 12, {scale = {0.08, 0.2, 0.08}, at = {0.28, 0.08, 0}, turn = -1.9})
	cone(0xffc531, 10, {scale = {0.11, 0.09, 0.11}, at = {0, 0.22, 0}})
	sphere(0xffc531, 8, 6, {scale = {0.05, 0.06, 0.05}, at = {0, 0.3, 0}})
	capsule(rgb(0xffc531), {-0.26, 0.14}, {-0.34, -0.04}, 0.03)
	end()

	for color, i in TILE_COLORS {
		shape.parade[i] = begin()
		capsule(rgb(0xc9c9d4), {0.2, -0.36}, {0.2, 0.32}, 0.028)
		post = {1, -0.06, 0.12}
		round_rect(rgb(color), 0.46, 0.3, 0.05)
		post = {1, 0, 0}
		sphere(WHITE, 10, 8, {scale = {0.07, 0.07, 0.03}, at = {-0.06, 0.12, 0.02}})
		end()
	}

	shape.rewind = begin()
	tri_left(rgb(0x4cc3ff), -0.17)
	tri_left(rgb(0x4cc3ff), 0.17)
	end()

	font()
}

// ---------- Animals ----------

// An ellipsoid sitting on the tile's face; `z` lifts it further out.
@(private = "file")
blob :: proc(color: u32, x, y, rx, ry: f32, z: f32 = 0, turn: f32 = 0, rz: f32 = 0.1) {
	sphere(color, 16, 10, {scale = {rx, ry, rz}, turn = turn, at = {x, y, FRONT + z}})
}

// A small upturned curve; two side by side make a cat's mouth.
@(private = "file")
smile :: proc(color: u32, x, y, size: f32) {
	STEPS :: 10
	for i in 0 ..< STEPS {
		a := PI + PI * (f32(i) + 0.5) / STEPS
		sphere(
			color,
			6,
			4,
			{scale = {size * PI / STEPS * 0.8, 0.01, 0.01}, turn = a + PI / 2, at = {x + math.cos(a) * size, y + math.sin(a) * size, FRONT + 0.14}},
		)
	}
}

// The cat is drawn small, then enlarged and centred on the tile.
@(private = "file")
fit_cat :: proc(dx, dy: f32) {
	post = {1.1, dx, dy - 0.07}
}

@(private = "file")
head :: proc(kind: int) {
	fur := FACE_COLORS[kind]
	switch kind {
	case 0:
		// red panda
		blob(fur, 0, -0.03, 0.37, 0.31, 0.02)
		for s in SIDES {
			blob(0xfff3e4, s * 0.15, 0.12, 0.07, 0.04, 0.09, s * -0.4, 0.05)
			blob(0xfff3e4, s * 0.23, -0.1, 0.11, 0.12, 0.05)
		}
		blob(0xfff3e4, 0, -0.15, 0.14, 0.1, 0.09)
		blob(EYE, 0, -0.1, 0.05, 0.035, 0.18, 0, 0.04)
	case 1:
		// cat: a grey tabby
		blob(fur, 0, 0.04, 0.35, 0.29, 0.03)
		blob(0x4d5770, 0, 0.245, 0.028, 0.07, 0.07, 0, 0.05)
		for s in SIDES {
			blob(fur, s * 0.19, -0.05, 0.21, 0.19, 0.02)
			blob(0x4d5770, s * 0.085, 0.235, 0.024, 0.052, 0.07, s * -0.25, 0.05)
			blob(0x4d5770, s * 0.345, 0, 0.055, 0.02, 0.06, s * 0.2, 0.05)
			blob(0x4d5770, s * 0.35, -0.075, 0.05, 0.018, 0.06, s * -0.05, 0.05)
			blob(WHITE, s * 0.06, -0.115, 0.09, 0.07, 0.1, 0, 0.05)
			blob(0xffa9b5, s * 0.255, -0.12, 0.05, 0.03, 0.09, 0, 0.03)
			smile(0x4a4458, s * 0.032, -0.115, 0.032)
		}
		blob(0xff7f93, 0, -0.075, 0.036, 0.025, 0.15, 0, 0.03)
	case 2:
		// frog
		blob(fur, 0, -0.07, 0.39, 0.28, 0.02)
		for s in SIDES {
			blob(fur, s * 0.19, 0.18, 0.14, 0.14, 0.02)
			blob(0xff9d9d, s * 0.27, -0.09, 0.065, 0.04, 0.09, 0, 0.03)
			blob(0x2c7a35, s * 0.07, -0.15, 0.085, 0.018, 0.12, s * 0.25, 0.03)
		}
	case 3:
		// penguin
		blob(fur, 0, 0, 0.37, 0.37, 0.02)
		for s in SIDES {
			blob(WHITE, s * 0.12, 0.02, 0.16, 0.18, 0.06)
			blob(0xffa3b5, s * 0.2, -0.1, 0.055, 0.035, 0.15, 0, 0.03)
		}
		blob(WHITE, 0, -0.15, 0.24, 0.16, 0.06)
		blob(0xff9a1f, 0, -0.07, 0.085, 0.055, 0.17, 0, 0.07)
	case:
		// bunny
		blob(fur, 0, -0.12, 0.34, 0.27, 0.03)
		for s in SIDES {
			blob(0xffbfd3, s * 0.22, -0.17, 0.06, 0.04, 0.1, 0, 0.03)
			blob(0xf3ecff, s * 0.05, -0.2, 0.065, 0.05, 0.11, 0, 0.04)
		}
		blob(0xff7fa5, 0, -0.15, 0.04, 0.028, 0.15, 0, 0.04)
	}
}

@(private = "file")
eyes :: proc(kind: int) {
	for s in SIDES do switch kind {
	case 1:
		blob(0x9df2c4, s * 0.16, 0.035, 0.092, 0.098, 0.11, 0, 0.04)
		blob(EYE, s * 0.155, 0.03, 0.064, 0.08, 0.13, 0, 0.035)
		blob(WHITE, s * 0.155 + 0.024, 0.065, 0.027, 0.029, 0.16, 0, 0.02)
	case 2:
		blob(WHITE, s * 0.19, 0.19, 0.1, 0.1, 0.07)
		blob(EYE, s * 0.18, 0.18, 0.055, 0.065, 0.15, 0, 0.04)
	case:
		x: f32 = 0.13 if kind == 3 else 0.14
		z: f32 = 0.16 if kind == 3 else 0.12
		blob(EYE, s * x, eye_y[kind], 0.05, 0.06, z, 0, 0.04)
		blob(WHITE, s * x + 0.015, eye_y[kind] + 0.022, 0.017, 0.017, z + 0.035, 0, 0.02)
	}
}

@(private = "file")
ear :: proc(kind: int, s: f32) {
	flat_cone :: proc(color: u32, x, y, size, turn, z: f32) {
		cone(color, 12, {scale = {size, size * 1.7, size * 0.4}, turn = turn, at = {x, y, FRONT + z}})
	}
	switch kind {
	case 0:
		blob(0xfff3e4, s * 0.27, 0.24, 0.12, 0.13)
		blob(0x6d2413, s * 0.26, 0.225, 0.065, 0.075, 0.06)
	case 1:
		flat_cone(0x76829b, s * 0.235, 0.27, 0.165, s * -0.3, 0)
		flat_cone(0xffb9c4, s * 0.23, 0.245, 0.095, s * -0.3, 0.05)
	case:
		blob(WHITE, s * 0.14, 0.25, 0.085, 0.2, 0, s * -0.12)
		blob(0xffa9c6, s * 0.14, 0.25, 0.045, 0.14, 0.05, s * -0.12)
	}
}

// Sits in the lower half of its egg.
@(private = "file")
chick :: proc() {
	YELLOW :: 0xffe75e
	for s in ([3]f32{-1, 0, 1}) do blob(YELLOW, s * 0.045, 0.41 - abs(s) * 0.02, 0.028, 0.075, -0.1, s * -0.5, 0.04)
	blob(YELLOW, 0, 0.06, 0.33, 0.33, -0.1, 0, 0.25)
	for s in SIDES {
		blob(EYE, s * 0.125, 0.13, 0.048, 0.06, 0.12, 0, 0.04)
		blob(WHITE, s * 0.125 + 0.015, 0.152, 0.017, 0.017, 0.155, 0, 0.02)
		blob(0xffa38a, s * 0.22, 0.05, 0.05, 0.03, 0.08, 0, 0.04)
	}
	blob(0xff8a1f, 0, 0.055, 0.075, 0.045, 0.15, 0, 0.06)

	SHELL :: 0xf6efff
	blob(SHELL, 0, -0.24, 0.37, 0.2, -0.08, 0, 0.3)
	for i in -2 ..= 2 {
		x := f32(i) * 0.135
		cone(SHELL, 8, {scale = {0.085, 0.15, 0.05}, at = {x, -0.09 + x * x * 0.3, FRONT + 0.17 - x * x * 1.4}})
	}
}

// ---------- Ice ----------

// Drawings on a 100 x 100 grid with y down, as in the web version's canvases.
@(private = "file")
sheet :: proc(x, y: f32) -> [2]f32 {
	return {x - 50, 50 - y}
}

// A thick frame with snow and icicles, see-through in the middle.
@(private = "file")
ice_block :: proc() {
	post.scale = 0.0104
	round_rect(rgb(0xaae4ff, 0.22), 96, 96, 18)
	band(rgb(0xa5e3ff), round_outline(96, 96, 18), round_outline(68, 68, 4))
	band(rgb(WHITE, 0.95), round_outline(75.5, 75.5, 13.75), round_outline(68.5, 68.5, 10.25))
	band(rgb(0x2f8fd6), round_outline(96, 96, 18), round_outline(87, 87, 13.5))
	lines := [6][6]f32 {
		{8, 24, 24, 8, 5, 1},
		{76, 92, 92, 76, 5, 1},
		{10, 84, 18, 92, 4, 1},
		{24, 56, 42, 38, 6, 0.9},
		{26, 68, 34, 60, 4, 0.9},
		{66, 82, 80, 68, 4, 0.9},
	}
	for l in lines do capsule(rgb(WHITE, l[5]), sheet(l[0], l[1]), sheet(l[2], l[3]), l[4] / 2)

	// The snow's lower edge, from right to left: a control point and an end point for each curve.
	edge := [13][4]f32 {
		{93, 29, 89, 20},
		{85, 14, 80, 20},
		{78, 28, 76, 36},
		{73.5, 27.5, 71, 19},
		{65, 13, 59, 18},
		{55, 24, 51, 18},
		{45, 13, 39, 18},
		{36.5, 24.5, 34, 31},
		{31.5, 25, 29, 19},
		{23, 13, 18, 21},
		{15.5, 30, 13, 39},
		{10.5, 30.5, 8, 22},
		{5, 24, 4, 18},
	}
	line: Line
	append(&line, [2]f32{96, 20})
	for e in edge do curve_to(&line, e.xy, e.zw)
	for b, i in line do if i > 0 do capsule(rgb(0x2f8fd6), sheet(line[i - 1].x, line[i - 1].y), sheet(b.x, b.y), 2.5)
	for b, i in line do if i > 0 {
		a := line[i - 1]
		quad(rgb(WHITE), rgb(WHITE), sheet(a.x, snow_top(a.x)), sheet(a.x, a.y), sheet(b.x, b.y), sheet(b.x, snow_top(b.x)))
	}
}

// Flat, but following the block's round corners.
@(private = "file")
snow_top :: proc(x: f32) -> f32 {
	past := max(0, abs(x - 50) - 30)
	return max(4, 20 - math.sqrt(max(0, 18 * 18 - past * past)))
}

// ---------- Boosters for the hints: stickers with a white border and a dark edge ----------

@(private = "file")
DARK :: 0x2b1a52

// A filled shape that bulges out from its first point, or a line if it has a width.
@(private = "file")
Part :: struct {
	line:  Line,
	color: u32,
	width: f32,
}

@(private = "file")
sticker :: proc(parts: []Part) {
	post.scale = 0.01
	Border :: struct {
		width: f32,
		color: u32,
	}
	for border in ([2]Border{{20, DARK}, {12, WHITE}}) do for &p in parts {
		stroke(&p.line, p.width + border.width, border.color, p.width == 0)
	}
	for &p in parts {
		if p.width > 0 do stroke(&p.line, p.width, p.color, false)
		else do fill(&p.line, p.color)
	}
}

@(private = "file")
stroke :: proc(line: ^Line, width: f32, color: u32, closed: bool) {
	for b, i in line do if i > 0 || closed {
		a := line[(i + len(line) - 1) % len(line)]
		capsule(rgb(color), sheet(a.x, a.y), sheet(b.x, b.y), width / 2)
	}
}

@(private = "file")
fill :: proc(line: ^Line, color: u32) {
	first := vertex_count
	for p in line do flat_vertex(rgb(color), sheet(p.x, p.y))
	fan(first, len(line))
}

@(private = "file")
points :: proc(list: ..[2]f32) -> (line: Line) {
	for p in list do append(&line, p)
	return
}

@(private = "file")
circle :: proc(x, y, r: f32) -> (line: Line) {
	for i in 0 ..< 32 {
		a := f32(i) / 32 * 2 * PI
		append(&line, [2]f32{x + math.cos(a) * r, y + math.sin(a) * r})
	}
	return
}

@(private = "file")
sticker_rocket :: proc() {
	body := points({50, 12})
	cubic_to(&body, {66, 24}, {68, 48}, {62, 70})
	append(&body, [2]f32{38, 70})
	cubic_to(&body, {32, 48}, {34, 24}, {50, 12})
	sticker(
		{
			{line = points({41, 72}, {59, 72}, {50, 89}), color = 0xffa51f},
			{line = points({38, 48}, {21, 66}, {21, 78}, {39, 70}), color = 0xff3b4e},
			{line = points({62, 48}, {79, 66}, {79, 78}, {61, 70}), color = 0xff3b4e},
			{line = body, color = 0xeef2ff},
		},
	)
	nose: Line
	for p in body do if p.y <= 32 do append(&nose, p)
	fill(&nose, 0xff3b4e)
	window, glass := circle(50, 47, 9), circle(50, 47, 6)
	fill(&window, DARK)
	fill(&glass, 0x4cc3ff)
}

@(private = "file")
sticker_bomb :: proc() {
	fuse := points({62, 34})
	curve_to(&fuse, {66, 20}, {78, 22})
	sticker({{line = fuse, color = 0xb98a5a, width = 7}, {line = circle(44, 58, 30), color = 0x3b3356}, {line = circle(80, 22, 9), color = 0xff8a1f}})
	spark := circle(80, 22, 5)
	fill(&spark, 0xffe45c)
	shine: Line
	for i in 0 ..= 8 {
		a := PI + f32(i) / 8 * PI * 0.42
		append(&shine, [2]f32{45 + math.cos(a) * 19, 57 + math.sin(a) * 19})
	}
	stroke(&shine, 6, WHITE, false)
}

@(private = "file")
sticker_disco :: proc() {
	sticker({{line = circle(48, 52, 34), color = WHITE}})
	// Curved mirror tiles, each in its own bright colour.
	tints := [5]u32{0xff2f9e, 0xffc800, 0x12b5ff, 0x8a45ff, 0x2fd673}
	across := [4]f32{-34, -13, 13, 34}
	at :: proc(x, y: f32) -> [2]f32 {
		past := (y - 52) / 34
		return {48 + x * math.sqrt(max(0, 1 - past * past)), y}
	}
	for row in 0 ..< 4 do for col in 0 ..< 3 {
		tile: Line
		y := 18 + f32(row) * 17
		for k in 0 ..= 4 do append(&tile, at(across[col], y + f32(k) * 17 / 4))
		for k in 0 ..= 4 do append(&tile, at(across[col + 1], y + 17 - f32(k) * 17 / 4))
		// Fanned from the middle of the tile, because one side of it may curve inwards.
		first := vertex_count
		middle := at((across[col] + across[col + 1]) / 2, y + 8.5)
		flat_vertex(rgb(tints[(row * 2 + col) % 5]), sheet(middle.x, middle.y))
		for p in tile do flat_vertex(rgb(tints[(row * 2 + col) % 5]), sheet(p.x, p.y))
		fan(first, len(tile) + 1)
		triangle(first, first + len(tile), first + 1)
		stroke(&tile, 1.5, WHITE, true)
	}
	sparkle(-14, 12, 12, 1)
}

// ---------- Letters ----------

// Strokes on a grid 4 wide and 6 tall: "x y" pairs of digits, with ; between strokes.
@(private = "file")
font :: proc() {
	Drawing :: struct {
		ch:      u8,
		strokes: string,
	}
	drawings := [?]Drawing {
		{'A', "00 26 40;12 32"},
		{'B', "33 03 00 30 41 42 33 44 45 36 06 03"},
		{'C', "45 36 16 05 01 10 30 41"},
		{'D', "00 06 26 44 42 20 00"},
		{'E', "46 06 00 40;03 33"},
		{'F', "00 06 46;03 33"},
		{'G', "45 36 16 05 01 10 30 41 43 23"},
		{'H', "00 06;40 46;03 43"},
		{'I', "20 26"},
		{'J', "46 41 30 10 01"},
		{'K', "00 06;46 03 40"},
		{'L', "06 00 40"},
		{'M', "00 06 23 46 40"},
		{'N', "00 06 40 46"},
		{'O', "16 05 01 10 30 41 45 36 16"},
		{'P', "00 06 36 45 44 33 03"},
		{'Q', "16 05 01 10 30 41 45 36 16;22 40"},
		{'R', "00 06 36 45 44 33 03;23 40"},
		{'S', "45 36 16 05 04 13 33 42 41 30 10 01"},
		{'T', "06 46;26 20"},
		{'U', "06 01 10 30 41 46"},
		{'V', "06 20 46"},
		{'W', "06 10 23 30 46"},
		{'X', "06 40;00 46"},
		{'Y', "06 23 46;23 20"},
		{'Z', "06 46 00 40"},
		{'0', "16 05 01 10 30 41 45 36 16"},
		{'1', "15 26 20"},
		{'2', "05 16 36 45 44 00 40"},
		{'3', "05 16 36 45 44 33 13;33 42 41 30 10 01"},
		{'4', "30 36 02 42"},
		{'5', "46 06 03 33 42 41 30 10 01"},
		{'6', "45 36 16 05 01 10 30 41 42 33 03"},
		{'7', "06 46 10"},
		{'8', "13 04 05 16 36 45 44 33 13 02 01 10 30 41 42 33"},
		{'9', "01 10 30 41 45 36 16 05 04 13 43"},
		{'!', "26 22;20 20"},
		{'.', "20 20"},
		{'/', "00 46"},
		{'-', "13 33"},
		{',', "21 10"},
		{'+', "03 10 46"}, // a tick
		{'*', "03 43;21 25"}, // a plus, as + is taken
	}
	HALF :: 0.62
	for &g in glyphs do g.width = 0.4
	for d in drawings {
		low, high: f32 = 9, 0
		for i := 0; i < len(d.strokes); i += 3 {
			low = min(low, f32(d.strokes[i] - '0'))
			high = max(high, f32(d.strokes[i] - '0'))
		}
		id := begin()
		post = {1.0 / 6, (HALF - low) / 6, 0}
		last: [2]f32
		for i := 0; i < len(d.strokes); i += 3 {
			p := [2]f32{f32(d.strokes[i] - '0'), f32(d.strokes[i + 1] - '0')}
			starts := i == 0 || d.strokes[i - 1] == ';'
			if !starts do capsule(rgb(WHITE), last, p, HALF)
			last = p
		}
		end()
		glyphs[d.ch] = {id, true, (high - low + 2 * HALF + 0.75) / 6}
	}
}

// ---------- Solid shapes ----------

@(private = "file")
Spot :: struct {
	scale: [3]f32,
	turn:  f32,
	at:    [3]f32,
}
@(private = "file")
AS_IS :: Spot{1, 0, 0}
// Applied to a whole mesh, after each shape's own spot.
@(private = "file")
post: struct {
	scale, dx, dy: f32,
}
// Leaves the normals out, so the light doesn't touch it.
@(private = "file")
unlit: bool

@(private = "file")
begin :: proc() -> Mesh_Id {
	append(&meshes, Mesh{first = index_count})
	post = {1, 0, 0}
	unlit = false
	return Mesh_Id(len(meshes) - 1)
}

@(private = "file")
end :: proc() {
	mesh := &meshes[len(meshes) - 1]
	mesh.count = index_count - mesh.first
}

@(private = "file")
vertex :: proc(color: u32, corner, normal: [3]f32, spot: Spot) {
	c, s := math.cos(spot.turn), math.sin(spot.turn)
	p, n := corner * spot.scale, normal / spot.scale
	push(
		{
			(p.x * c - p.y * s + spot.at.x) * post.scale + post.dx,
			(p.x * s + p.y * c + spot.at.y) * post.scale + post.dy,
			p.z + spot.at.z,
		},
		0 if unlit else unit({n.x * c - n.y * s, n.x * s + n.y * c, n.z}),
		rgb(color),
	)
}

@(private = "file")
push :: proc(pos, normal: [3]f32, color: [4]u8) {
	vertices[vertex_count] = {pos, normal, color}
	vertex_count += 1
}

@(private = "file")
triangle :: proc(a, b, c: int) {
	indices[index_count] = u32(a)
	indices[index_count + 1] = u32(b)
	indices[index_count + 2] = u32(c)
	index_count += 3
}

// Joins a grid of vertices that was just added, `across` in each row.
@(private = "file")
grid :: proc(first, across, rows: int) {
	for r in 0 ..< rows - 1 do for k in 0 ..< across - 1 {
		a := first + r * across + k
		triangle(a, a + 1, a + across)
		triangle(a + 1, a + across + 1, a + across)
	}
}

@(private = "file")
sphere :: proc(color: u32, around, down: int, spot: Spot) {
	first := vertex_count
	for j in 0 ..= down do for i in 0 ..= around {
		u := f32(i) / f32(around) * 2 * PI
		v := f32(j) / f32(down) * PI
		p := [3]f32{-math.cos(u) * math.sin(v), math.cos(v), math.sin(u) * math.sin(v)}
		vertex(color, p, p, spot)
	}
	grid(first, around + 1, down + 1)
}

// One unit wide in radius and one tall, pointing up, with a base.
@(private = "file")
cone :: proc(color: u32, around: int, spot: Spot) {
	first := vertex_count
	for y in ([2]f32{-0.5, 0.5}) do for i in 0 ..= around {
		a := f32(i) / f32(around) * 2 * PI
		r := 0.5 - y
		vertex(color, {math.sin(a) * r, y, math.cos(a) * r}, {math.sin(a), 1, math.cos(a)}, spot)
	}
	grid(first, around + 1, 2)
	lid(color, around, 1, -0.5, -1, spot)
}

@(private = "file")
cylinder :: proc(color: u32, top, bottom, height: f32, spot := AS_IS) {
	AROUND :: 20
	first := vertex_count
	for r, k in ([2]f32{bottom, top}) do for i in 0 ..= AROUND {
		a := f32(i) / AROUND * 2 * PI
		vertex(color, {math.sin(a) * r, SIDES[k] * height / 2, math.cos(a) * r}, {math.sin(a), (bottom - top) / height, math.cos(a)}, spot)
	}
	grid(first, AROUND + 1, 2)
	lid(color, AROUND, top, height / 2, 1, spot)
	lid(color, AROUND, bottom, -height / 2, -1, spot)
}

@(private = "file")
lid :: proc(color: u32, around: int, r, y, up: f32, spot: Spot) {
	first := vertex_count
	for i in 0 ..< around {
		a := f32(i) / f32(around) * 2 * PI
		vertex(color, {math.sin(a) * r, y, math.cos(a) * r}, {0, up, 0}, spot)
	}
	fan(first, around)
}

// A box with rounded edges and corners.
@(private = "file")
box :: proc(color: u32, w, h, d: f32, spot := AS_IS) {
	N :: 3 // steps in each rounded edge
	half := [3]f32{w / 2, h / 2, d / 2}
	r := min(w, h, d) * 0.3
	// -1 to 0 over the first edge, then 0 to 1 over the second.
	bend :: proc(i: int) -> f32 {
		k := f32(i) / N - 1 if i <= N else f32(i - N - 1) / N
		return math.tan(k * PI / 4)
	}
	for axis in 0 ..< 3 do for side in SIDES {
		first := vertex_count
		u, v := (axis + 1) % 3, (axis + 2) % 3
		for j in 0 ..< 2 * N + 2 do for i in 0 ..< 2 * N + 2 {
			n, p: [3]f32
			n[axis], n[u], n[v] = side, bend(i), bend(j)
			n = unit(n)
			p[axis] = side * (half[axis] - r) + n[axis] * r
			p[u] = (r - half[u] if i <= N else half[u] - r) + n[u] * r
			p[v] = (r - half[v] if j <= N else half[v] - r) + n[v] * r
			vertex(color, p, n, spot)
		}
		grid(first, 2 * N + 2, 2 * N + 2)
	}
}

// Mostly the colour it clears, with bright facets.
@(private = "file")
mirror_ball :: proc(color: u32, size: f32) {
	T :: 1.6180339887
	corners := [12][3]f32 {
		{-1, T, 0}, {1, T, 0}, {-1, -T, 0}, {1, -T, 0}, {0, -1, T}, {0, 1, T},
		{0, -1, -T}, {0, 1, -T}, {T, 0, -1}, {T, 0, 1}, {-T, 0, -1}, {-T, 0, 1},
	}
	faces := [20][3]int {
		{0, 11, 5}, {0, 5, 1}, {0, 1, 7}, {0, 7, 10}, {0, 10, 11}, {1, 5, 9}, {5, 11, 4},
		{11, 10, 2}, {10, 7, 6}, {7, 1, 8}, {3, 9, 4}, {3, 4, 2}, {3, 2, 6}, {3, 6, 8},
		{3, 8, 9}, {4, 9, 5}, {2, 4, 11}, {6, 2, 10}, {8, 6, 7}, {9, 8, 1},
	}
	facets := [4]u32{WHITE, 0xff8ad4, 0x8af3ff, 0xfff08a}
	N :: 4
	facet := 0
	for f in faces do for i in 0 ..< N do for j in 0 ..< N - i do for half in 0 ..< 2 {
		if half == 1 && i + j + 2 > N do continue
		at := [3][2]int{{i, j}, {i + 1, j}, {i, j + 1}}
		if half == 1 do at = {{i + 1, j}, {i + 1, j + 1}, {i, j + 1}}
		first := vertex_count
		for k in at {
			b, c := f32(k[0]) / N, f32(k[1]) / N
			p := unit(corners[f[0]] * (1 - b - c) + corners[f[1]] * b + corners[f[2]] * c)
			vertex(facets[facet / 3 % 4] if facet % 3 == 0 else color, p, p, {scale = size})
		}
		triangle(first, first + 1, first + 2)
		facet += 1
	}
}

// ---------- Flat shapes ----------

// Points along a curve or around a shape.
@(private = "file")
Line :: [dynamic; 96][2]f32
@(private = "file")
CORNER :: 8 // steps in each rounded corner

@(private = "file")
flat_vertex :: proc(color: [4]u8, p: [2]f32) {
	push({p.x * post.scale + post.dx, p.y * post.scale + post.dy, 0}, 0, color)
}

// Fills an outline that bulges out from its first vertex.
@(private = "file")
fan :: proc(first, count: int) {
	for i in 1 ..< count - 1 do triangle(first, first + i, first + i + 1)
}

@(private = "file")
quad :: proc(low, high: [4]u8, a, b, c, d: [2]f32) {
	first := vertex_count
	flat_vertex(low, a)
	flat_vertex(low, b)
	flat_vertex(high, c)
	flat_vertex(high, d)
	fan(first, 4)
}

@(private = "file")
round_outline :: proc(w, h, r: f32) -> (out: Line) {
	for c in 0 ..< 4 do for k in 0 ..= CORNER {
		a := (f32(c) + f32(k) / CORNER) * PI / 2
		x := w / 2 - r if c == 0 || c == 3 else r - w / 2
		y := h / 2 - r if c < 2 else r - h / 2
		append(&out, [2]f32{x + math.cos(a) * r, y + math.sin(a) * r})
	}
	return
}

@(private = "file")
round_rect :: proc(color: [4]u8, w, h, r: f32) {
	first := vertex_count
	outline := round_outline(w, h, r)
	for p in outline do flat_vertex(color, p)
	fan(first, len(outline))
}

// Fills between two outlines.
@(private = "file")
band :: proc(color: [4]u8, outer, inner: Line) {
	first := vertex_count
	for line in ([2]Line{outer, inner}) {
		line := line
		for p in line do flat_vertex(color, p)
		flat_vertex(color, line[0])
	}
	grid(first, len(outer) + 1, 2)
}

// A line with round ends.
@(private = "file")
capsule :: proc(color: [4]u8, from, to: [2]f32, r: f32) {
	STEPS :: 8
	along := math.atan2(to.y - from.y, to.x - from.x)
	first := vertex_count
	for at, side in ([2][2]f32{to, from}) do for k in 0 ..= STEPS {
		a := along + (f32(side) - 0.5 + f32(k) / STEPS) * PI
		flat_vertex(color, at + {math.cos(a), math.sin(a)} * r)
	}
	fan(first, 2 * (STEPS + 1))
}

// Four points around (x, y), curving inwards to `waist` between them.
@(private = "file")
sparkle :: proc(x, y, r, waist: f32) {
	STEPS :: 6
	first := vertex_count
	flat_vertex(rgb(WHITE), {x, y})
	line: Line
	for c in ([4][2]f32{{0, 1}, {1, 0}, {0, -1}, {-1, 0}}) {
		next := [2]f32{c.y, -c.x}
		append(&line, c * r)
		curve_to(&line, (c + next) * waist, next * r, STEPS)
	}
	for p in line do flat_vertex(rgb(WHITE), {x, y} + p)
	fan(first, len(line) + 1)
}

@(private = "file")
star :: proc() {
	first := vertex_count
	flat_vertex(rgb(WHITE), 0)
	for i in 0 ..= 10 {
		a := PI / 2 + f32(i) / 10 * 2 * PI
		r: f32 = 1 if i % 2 == 0 else 0.45
		flat_vertex(rgb(WHITE), {math.cos(a), math.sin(a)} * r)
	}
	fan(first, 12)
}

// A flat triangle pointing left, for the rewind mark.
@(private = "file")
tri_left :: proc(color: [4]u8, x: f32) {
	first := vertex_count
	flat_vertex(color, {x + 0.18, 0.28})
	flat_vertex(color, {x + 0.18, -0.28})
	flat_vertex(color, {x - 0.2, 0})
	fan(first, 3)
}

@(private = "file")
curve_to :: proc(line: ^Line, control, to: [2]f32, steps := 6) {
	from := line[len(line) - 1]
	for i in 1 ..= steps {
		k := f32(i) / f32(steps)
		j := 1 - k
		append(line, j * j * from + 2 * j * k * control + k * k * to)
	}
}

@(private = "file")
cubic_to :: proc(line: ^Line, c1, c2, to: [2]f32) {
	from := line[len(line) - 1]
	for i in 1 ..= 16 {
		k := f32(i) / 16
		j := 1 - k
		append(line, j * j * j * from + 3 * j * j * k * c1 + 3 * j * k * k * c2 + k * k * k * to)
	}
}

// ---------- Numbers ----------

@(private = "file")
unit :: proc(v: [3]f32) -> [3]f32 {
	return v / math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z)
}

@(private = "file")
rgb :: proc(hex: u32, alpha: f32 = 1) -> [4]u8 {
	return {u8(hex >> 16), u8(hex >> 8), u8(hex), u8(alpha * 255)}
}
