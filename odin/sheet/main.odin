package sheet

// The sprite sheet tool: every visual in the game, drawn into one image, so the
// look of the animals and the boosters can be reviewed, or handed to an artist.
//
//   node odin/build.mjs sheet        builds and runs it; it writes out/sprite-sheet.png
//
// It draws the meshes of the game package with the light of shader.glsl, worked
// out by hand, so the sheet looks as the game does, without opening a window.

import "base:runtime"
import "core:compress/deflate"
import "core:fmt"
import "core:math"
import "core:os"
import game ".."

SS :: 2                // supersampling: the sheet is drawn twice as large, then shrunk
TILE :: 120            // a visual's box, in pixels
LABEL :: 26            // the strip under a visual for its name
TEXT_H :: 11           // the name's height, in pixels
PAD :: 10              // space around a visual, in pixels
COLS :: 8              // visuals per row
BACKGROUND :: 0x2b1a52 // the dark purple of the sticker borders, so the visuals stand out

Visual :: struct {
	name:  string,
	ids:   [6]game.Mesh_Id,
	n_ids: int,
}

// ---------- What is drawn ----------

// Every visual in the game, in the order of the sheet. An animal is drawn
// the way the game draws it: tile, head, eyes and ears together. The frog
// and the penguin have no ears, as in shapes.odin.
sheet_visuals :: proc() -> (out: [48]Visual, n: int) {
	animals := [5]string{"red panda", "cat", "frog", "penguin", "bunny"}
	for i in 0 ..< 5 {
		out[n].name = animals[i]
		out[n].ids[0] = game.shape.animal[i]
		out[n].ids[1] = game.shape.head[i]
		out[n].ids[2] = game.shape.eyes[i]
		out[n].n_ids = 3
		if i == 0 || i == 1 || i == 4 {
			// The frog and the penguin have no ears.
			out[n].ids[3] = game.shape.ears[i][0]
			out[n].ids[4] = game.shape.ears[i][1]
			out[n].n_ids = 5
		}
		n += 1
	}
	discos := [5]string{"disco 1", "disco 2", "disco 3", "disco 4", "disco 5"}
	for i in 0 ..< 5 {
		out[n].name = discos[i]
		out[n].ids[0] = game.shape.disco[i]
		out[n].n_ids = 1
		n += 1
	}
	rest := [33]struct {
		name: string,
		id:   game.Mesh_Id,
	}{
		{"rocket", game.shape.rocket},
		{"bomb", game.shape.bomb},
		{"crate", game.shape.crate},
		{"chick", game.shape.chick},
		{"ice", game.shape.ice},
		{"ice box", game.shape.ice_box},
		{"sticker rocket", game.shape.sticker_rocket},
		{"sticker bomb", game.shape.sticker_bomb},
		{"sticker disco", game.shape.sticker_disco},
		{"arrow", game.shape.arrow},
		{"backing", game.shape.backing},
		{"bit", game.shape.bit},
		{"sparkle", game.shape.sparkle},
		{"ring", game.shape.ring},
		{"chip", game.shape.chip},
		{"sky", game.shape.sky},
		{"square", game.shape.square},
		{"disc", game.shape.disc},
		{"star", game.shape.star},
		{"blowtorch", game.shape.blowtorch},
		{"dynamite", game.shape.dynamite},
		{"hourglass", game.shape.hourglass},
		{"gift", game.shape.gift},
		{"egg", game.shape.egg},
		{"boomerang", game.shape.boomerang},
		{"tornado", game.shape.tornado},
		{"paintbrush", game.shape.paintbrush[1]},
		{"raincloud", game.shape.raincloud},
		{"bee swarm", game.shape.bees},
		{"meteor shower", game.shape.meteor},
		{"genie", game.shape.genie},
		{"parade", game.shape.parade[1]},
		{"rewind", game.shape.rewind},
	}
	for r in rest {
		out[n].name = r.name
		out[n].ids[0] = r.id
		out[n].n_ids = 1
		n += 1
	}
	return
}

// ---------- Drawing ----------

// A vertex on its way to a pixel: where it lands on the sheet, how close it
// is, the normal for the light, and the colour in linear light, as the
// shader sees it.
Pt :: struct {
	x, y, z:    f32,
	nx, ny, nz: f32,
	r, g, b, a: f32,
}

to_linear :: proc(v: f32) -> f32 {
	return v / 12.92 if v < 0.04045 else math.pow((v + 0.055) / 1.055, 2.4)
}

to_srgb :: proc(v: f32) -> f32 {
	return v * 12.92 if v < 0.0031308 else 1.055 * math.pow(max(v, 0), 1 / 2.4) - 0.055
}

// The light of shader.glsl: a sky light, a sun, and a little shine. What
// has no normal takes no light, as in the shader.
shade :: proc(p: Pt) -> (r, g, b: f32) {
	nx, ny, nz := p.nx, p.ny, p.nz
	nn2 := nx * nx + ny * ny + nz * nz
	if nn2 < 0.000001 do return p.r, p.g, p.b
	k := 1 / math.sqrt(nn2)
	nx, ny, nz = nx * k, ny * k, nz * k
	SUN := [3]f32{-0.26726, 0.53452, 0.80178}
	sun := max(nx * SUN[0] + ny * SUN[1] + nz * SUN[2], 0) * 1.5
	mix := ny * 0.5 + 0.5
	sky0 := (0.485 + 0.515 * mix) * 2.3
	sky1 := (0.397 + 0.603 * mix) * 2.3
	sky2 := (0.584 + 0.416 * mix) * 2.3
	hx, hy, hz := SUN[0], SUN[1], SUN[2] + 1
	hl := 1 / math.sqrt(hx * hx + hy * hy + hz * hz)
	hx, hy, hz = hx * hl, hy * hl, hz * hl
	shine := 0.033 * 0.25 * 23.5 * math.pow(max(nx * hx + ny * hy + nz * hz, 0), 45)
	r = min((p.r * (sky0 + sun) + shine * sun) / math.PI, 1)
	g = min((p.g * (sky1 + sun) + shine * sun) / math.PI, 1)
	b = min((p.b * (sky2 + sun) + shine * sun) / math.PI, 1)
	return
}

// One vertex of a mesh, placed on the sheet. The sheet counts down, the
// shapes count up.
pt :: proc(v: game.Vertex, ox, oy, scale: f32) -> Pt {
	return {
		x = v.pos.x * scale + ox,
		y = oy - v.pos.y * scale,
		z = v.pos.z,
		nx = v.normal.x,
		ny = v.normal.y,
		nz = v.normal.z,
		r = to_linear(f32(v.color[0]) / 255),
		g = to_linear(f32(v.color[1]) / 255),
		b = to_linear(f32(v.color[2]) / 255),
		a = f32(v.color[3]) / 255,
	}
}

edge :: proc(a, b, p: [2]f32) -> f32 {
	return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x)
}

// Draws one triangle into the sheet. The nearest surface wins, and the
// colour lands on whatever is under it, as the game's blending does.
trap :: proc(a, b, c: Pt, sheet: []u8, w, h: int, zbuf: []f32) {
	x0 := max(0, int(math.floor(min(a.x, min(b.x, c.x)))))
	x1 := min(w - 1, int(math.ceil(max(a.x, max(b.x, c.x)))))
	y0 := max(0, int(math.floor(min(a.y, min(b.y, c.y)))))
	y1 := min(h - 1, int(math.ceil(max(a.y, max(b.y, c.y)))))
	area := edge([2]f32{a.x, a.y}, [2]f32{b.x, b.y}, [2]f32{c.x, c.y})
	if area == 0 do return
	tol := 1e-6 * abs(area)
	for y in y0 ..= y1 {
		for x in x0 ..= x1 {
			p := [2]f32{f32(x) + 0.5, f32(y) + 0.5}
			ea := edge([2]f32{b.x, b.y}, [2]f32{c.x, c.y}, p)
			eb := edge([2]f32{c.x, c.y}, [2]f32{a.x, a.y}, p)
			ec := edge([2]f32{a.x, a.y}, [2]f32{b.x, b.y}, p)
			if (ea < -tol || eb < -tol || ec < -tol) && (ea > tol || eb > tol || ec > tol) do continue
			la, lb, lc := ea / area, eb / area, ec / area
			at := (y * w + x) * 4
			z := la * a.z + lb * b.z + lc * c.z
			// Equal depths keep the order they were built in, back to front,
			// which is how the flat stickers are layered.
			if z < zbuf[y * w + x] do continue
			zbuf[y * w + x] = z
			n := Pt{
				nx = la * a.nx + lb * b.nx + lc * c.nx,
				ny = la * a.ny + lb * b.ny + lc * c.ny,
				nz = la * a.nz + lb * b.nz + lc * c.nz,
				r = la * a.r + lb * b.r + lc * c.r,
				g = la * a.g + lb * b.g + lc * c.g,
				b = la * a.b + lb * b.b + lc * c.b,
				a = la * a.a + lb * b.a + lc * c.a,
			}
			sr, sg, sb := shade(n)
			aa := n.a
			sheet[at + 0] = u8((to_srgb(sr) * 255 * aa + f32(sheet[at + 0]) * (1 - aa)) + 0.5)
			sheet[at + 1] = u8((to_srgb(sg) * 255 * aa + f32(sheet[at + 1]) * (1 - aa)) + 0.5)
			sheet[at + 2] = u8((to_srgb(sb) * 255 * aa + f32(sheet[at + 2]) * (1 - aa)) + 0.5)
		}
	}
}

// Draws one mesh, placed by ox, oy and a scale.
mesh_tris :: proc(id: game.Mesh_Id, ox, oy, scale: f32, sheet: []u8, w, h: int, zbuf: []f32) {
	m := game.meshes[id]
	for j := 0; j + 2 < m.count; j += 3 {
		a := pt(game.vertices[game.indices[m.first + j]], ox, oy, scale)
		b := pt(game.vertices[game.indices[m.first + j + 1]], ox, oy, scale)
		c := pt(game.vertices[game.indices[m.first + j + 2]], ox, oy, scale)
		trap(a, b, c, sheet, w, h, zbuf)
	}
}

// Fits a visual into its box and draws it, in the room it takes.
draw_visual :: proc(v: Visual, tile_x, tile_y: int, sheet: []u8, w, h: int, zbuf: []f32) {
	x0, y0, x1, y1: f32 = 1e30, 1e30, -1e30, -1e30
	for k in 0 ..< v.n_ids {
		m := game.meshes[v.ids[k]]
		for j in 0 ..< m.count {
			p := game.vertices[game.indices[m.first + j]].pos
			x0, x1 = min(x0, p.x), max(x1, p.x)
			y0, y1 = min(y0, p.y), max(y1, p.y)
		}
	}
	if x1 <= x0 || y1 <= y0 do return
	margin: f32 = 6
	size := f32(TILE * SS) - 2 * margin
	scale := min(size / (x1 - x0), size / (y1 - y0))
	ox := f32(tile_x) + (f32(TILE * SS) - (x1 - x0) * scale) / 2 - x0 * scale
	oy := f32(tile_y) + (f32(TILE * SS) - (y1 - y0) * scale) / 2 + y1 * scale
	for k in 0 ..< v.n_ids do mesh_tris(v.ids[k], ox, oy, scale, sheet, w, h, zbuf)
}

// The room all the letters share, so the names sit on one line.
gx0, gy0, gx1, gy1: f32

glyph_space :: proc() {
	gx0, gy0, gx1, gy1 = 1e30, 1e30, -1e30, -1e30
	for g in game.glyphs {
		if !g.drawn do continue
		m := game.meshes[g.mesh]
		for j in 0 ..< m.count {
			p := game.vertices[game.indices[m.first + j]].pos
			gx0, gx1 = min(gx0, p.x), max(gx1, p.x)
			gy0, gy1 = min(gy0, p.y), max(gy1, p.y)
		}
	}
}

upper :: proc(ch: u8) -> u8 {
	return ch - 32 if ch >= 'a' && ch <= 'z' else ch
}

glyph_advance :: proc(ch: u8, scale: f32) -> f32 {
	if ch == ' ' do return 0.5 * scale
	g := game.glyphs[ch]
	if !g.drawn do return 0.5 * scale
	return g.width * scale
}

// The name under a visual, in the game's own letters, capitalised.
draw_label :: proc(name: string, cx, baseline: int, sheet: []u8, w, h: int, zbuf: []f32) {
	scale := f32(TEXT_H * SS) / (gy1 - gy0)
	width: f32 = 0
	for i in 0 ..< len(name) do width += glyph_advance(upper(name[i]), scale)
	x := f32(cx) - width / 2
	for i in 0 ..< len(name) {
		ch := upper(name[i])
		if ch == ' ' {
			x += 0.5 * scale
			continue
		}
		g := game.glyphs[ch]
		if !g.drawn do continue
		mesh_tris(g.mesh, x - gx0 * scale, f32(baseline) + gy0 * scale, scale, sheet, w, h, zbuf)
		x += g.width * scale
	}
}

// ---------- The image ----------

crc32 :: proc(data: []u8) -> u32 {
	c := u32(0xffffffff)
	for b in data {
		c = c ~ u32(b)
		for _ in 0 ..< 8 do c = (c >> 1) ~ (0xedb88320 if c & 1 != 0 else 0)
	}
	return ~c
}

put32 :: proc(out: ^[dynamic]u8, n: u32) {
	append(out, u8(n >> 24), u8(n >> 16), u8(n >> 8), u8(n))
}

chunk :: proc(out: ^[dynamic]u8, kind: string, data: []u8) {
	put32(out, u32(len(data)))
	start := len(out^)
	append(out, kind)
	for b in data do append(out, b)
	put32(out, crc32(out^[start:]))
}

write_png :: proc(px: []u8, w, h: int, path: string) {
	raw: [dynamic]u8
	for y in 0 ..< h {
		append(&raw, 0) // no filter
		for b in px[y * w * 4:(y + 1) * w * 4] do append(&raw, b)
	}
	idat: [dynamic]u8
	if err := deflate.compress_zlib_to_dynamic(&idat, raw[:]); err != nil {
		fmt.eprintln("the image could not be compressed:", err)
		os.exit(1)
	}
	out: [dynamic]u8
	append(&out, 137, 80, 78, 71, 13, 10, 26, 10)
	ihdr: [dynamic]u8
	put32(&ihdr, u32(w))
	put32(&ihdr, u32(h))
	append(&ihdr, 8, 6, 0, 0, 0) // 8 bits, truecolour with alpha, no tricks
	chunk(&out, "IHDR", ihdr[:])
	chunk(&out, "IDAT", idat[:])
	chunk(&out, "IEND", nil)
	if fail := os.write_entire_file_from_bytes(path, out[:]); fail != nil {
		fmt.eprintln(path, "could not be written:", fail)
		os.exit(1)
	}
}

// ---------- The tool ----------

// Builds the shapes, draws every visual and its name into one image, and
// writes it as a PNG. The path is the first argument, out/sprite-sheet.png
// by default.
main :: proc() {
	context = runtime.default_context()
	game.build_shapes()
	visuals, n := sheet_visuals()
	glyph_space()

	cell_w := (TILE + 2 * PAD) * SS
	cell_h := (TILE + LABEL + 2 * PAD) * SS
	rows := (n + COLS - 1) / COLS
	sw, sh := COLS * cell_w, rows * cell_h

	sheet := make([]u8, sw * sh * 4)
	for i in 0 ..< sw * sh {
		sheet[i * 4 + 0] = u8((BACKGROUND >> 16) & 0xff)
		sheet[i * 4 + 1] = u8((BACKGROUND >> 8) & 0xff)
		sheet[i * 4 + 2] = u8(BACKGROUND & 0xff)
		sheet[i * 4 + 3] = 255
	}
	zbuf := make([]f32, sw * sh)
	for i in 0 ..< sw * sh do zbuf[i] = -1e30

	for i in 0 ..< n {
		col, row := i % COLS, i / COLS
		cell_x, cell_y := col * cell_w, row * cell_h
		draw_visual(visuals[i], cell_x + PAD * SS, cell_y + PAD * SS, sheet, sw, sh, zbuf)
		draw_label(visuals[i].name, cell_x + cell_w / 2, cell_y + cell_h - PAD * SS, sheet, sw, sh, zbuf)
	}

	// Shrink to the size the file shows.
	w, h := sw / SS, sh / SS
	final := make([]u8, w * h * 4)
	for y in 0 ..< h {
		for x in 0 ..< w {
			for c in 0 ..< 4 {
				total: u32 = 0
				for dy in 0 ..< SS {
					for dx in 0 ..< SS {
						total += u32(sheet[((y * SS + dy) * sw + x * SS + dx) * 4 + c])
					}
				}
				final[(y * w + x) * 4 + c] = u8(total / (SS * SS))
			}
		}
	}

	path := "out/sprite-sheet.png"
	if len(os.args) > 1 do path = os.args[1]
	write_png(final, w, h, path)
	fmt.printf("wrote %s: %d by %d, %d visuals\n", path, w, h, n)
}