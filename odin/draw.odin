package game

// Collects what to draw in a frame, then draws equal shapes together.
// One unit is one cell of the board, and (0, 0) is the middle of the window.

import "core:math"
import "rules"
import sg "sokol-odin/sokol/gfx"

// In the order they are drawn.
Layer :: enum u8 {
	Sky,
	Board, // marks where the board is, so tiles waiting above it or passing behind a hole stay hidden
	Tiles,
	Ice,
	Free, // solid things that may leave the board
	Glow, // see-through things that may leave the board
	Veil, // covers the game behind a menu
	Front, // the menu itself
	Mask, // marks, with the stencil, where the microui menu may draw
	UI, // the microui menu, only inside the mark
}

@(private = "file")
Pass :: enum u8 {
	Mark,
	Inside,
	Inside_Clear,
	Solid,
	Clear,
	UI_Mark, // writes the stencil where the menu's window is
	UI, // draws the menu's commands, only where the stencil says so
}

@(private = "file")
PASS_OF := [Layer]Pass {
	.Sky   = .Solid,
	.Board = .Mark,
	.Tiles = .Inside,
	.Ice   = .Inside_Clear,
	.Free  = .Solid,
	.Glow  = .Clear,
	.Veil  = .Clear,
	.Front = .Solid,
	.Mask  = .UI_Mark,
	.UI    = .UI,
}

// The top three rows of a matrix. Each call moves, turns or scales what is drawn inside it.
Place :: struct {
	rows: [3][4]f32,
}
HERE :: Place{{{1, 0, 0, 0}, {0, 1, 0, 0}, {0, 0, 1, 0}}}

moved :: proc(m: Place, x, y: f32, z: f32 = 0) -> Place {
	m := m
	for &r in m.rows do r[3] += r[0] * x + r[1] * y + r[2] * z
	return m
}

scaled :: proc(m: Place, x, y, z: f32) -> Place {
	m := m
	for &r in m.rows do r *= {x, y, z, 1}
	return m
}

// Around the axis that points out of the screen, or in the plane of two other axes.
turned :: proc(m: Place, angle: f32, a := 0, b := 1) -> Place {
	m := m
	c, s := math.cos(angle), math.sin(angle)
	for &r in m.rows do r[a], r[b] = r[a] * c + r[b] * s, r[b] * c - r[a] * s
	return m
}

Color :: [4]f32
PLAIN :: Color{1, 1, 1, 1}

@(private = "file")
Instance :: struct {
	place: Place,
	tint:  Color,
}
@(private = "file")
MOST :: 8192
@(private = "file")
KEYS :: len(Layer) * MAX_MESHES

@(private = "file")
waiting, sorted: [MOST]Instance
@(private = "file")
keys: [MOST]u16
@(private = "file")
waiting_count: int
@(private = "file")
pipelines: [Pass]sg.Pipeline
@(private = "file")
bindings: sg.Bindings

draw_setup :: proc() {
	build_shapes()
	bindings.vertex_buffers[0] = sg.make_buffer(
		{usage = {vertex_buffer = true}, data = {&vertices, uint(vertex_count) * size_of(Vertex)}},
	)
	bindings.index_buffer = sg.make_buffer({usage = {index_buffer = true}, data = {&indices, uint(index_count) * size_of(u32)}})
	bindings.vertex_buffers[1] = sg.make_buffer({usage = {vertex_buffer = true, write_transient = true}, size = size_of(sorted)})

	program := sg.make_shader(shape_shader_desc(sg.query_backend()))
	for &p, pass in pipelines do p = make_pipeline(program, pass)
}

@(private = "file")
make_pipeline :: proc(program: sg.Shader, pass: Pass) -> sg.Pipeline {
	desc: sg.Pipeline_Desc
	desc.shader = program
	desc.index_type = .UINT32
	desc.layout.buffers[0].stride = size_of(Vertex)
	desc.layout.buffers[1] = {stride = size_of(Instance), step_func = .PER_INSTANCE}
	desc.layout.attrs[ATTR_shape_position] = {format = .FLOAT3, offset = i32(offset_of(Vertex, pos))}
	desc.layout.attrs[ATTR_shape_normal] = {format = .FLOAT3, offset = i32(offset_of(Vertex, normal))}
	desc.layout.attrs[ATTR_shape_color0] = {format = .UBYTE4N, offset = i32(offset_of(Vertex, color))}
	for attr, i in ([4]int{ATTR_shape_row0, ATTR_shape_row1, ATTR_shape_row2, ATTR_shape_tint}) {
		desc.layout.attrs[attr] = {format = .FLOAT4, buffer_index = 1, offset = i32(16 * i)}
	}

	see_through := pass == .Clear || pass == .Inside_Clear
	desc.depth = {compare = .LESS_EQUAL, write_enabled = !see_through}
	if see_through do desc.colors[0].blend = {
		enabled          = true,
		src_factor_rgb   = .SRC_ALPHA,
		dst_factor_rgb   = .ONE_MINUS_SRC_ALPHA,
		src_factor_alpha = .ONE,
		dst_factor_alpha = .ONE_MINUS_SRC_ALPHA,
	}
	switch pass {
	case .UI_Mark:
		// Only the stencil is written: the menu's window is marked here with ref 2,
		// and the UI pass below draws only where the mark is.
		desc.depth = {compare = .ALWAYS}
		desc.colors[0].write_mask = .NONE
		face: sg.Stencil_Face_State = {compare = .ALWAYS, pass_op = .REPLACE}
		desc.stencil = {enabled = true, front = face, back = face, read_mask = 255, write_mask = 255, ref = 2}
	case .UI:
		desc.depth = {compare = .ALWAYS}
		face: sg.Stencil_Face_State = {compare = .EQUAL}
		desc.stencil = {enabled = true, front = face, back = face, read_mask = 255, write_mask = 255, ref = 2}
	case .Mark, .Inside, .Inside_Clear, .Solid, .Clear:
		if pass != .Solid && pass != .Clear {
			face: sg.Stencil_Face_State = {compare = .EQUAL}
			if pass == .Mark do face = {compare = .ALWAYS, pass_op = .REPLACE}
			desc.stencil = {enabled = true, front = face, back = face, read_mask = 255, write_mask = 255, ref = 1}
		}
	}
	return sg.make_pipeline(desc)
}

draw_calls: int // in the last frame

put :: proc(layer: Layer, shape: Mesh_Id, place: Place, tint := PLAIN) {
	if waiting_count == MOST do return
	waiting[waiting_count] = {place, tint}
	keys[waiting_count] = u16(int(layer) * MAX_MESHES + int(shape))
	waiting_count += 1
}

// Draws everything that was put. `across` and `up` are the size of the window in cells.
draw_all :: proc(across, up: f32) {
	prof("draw_all")
	// Counting sort: equal shapes end up side by side, and otherwise the order stays.
	@(static) starts, next: [KEYS + 1]u32
	sort_and_upload(&starts, &next)
	draw_calls = 0
	prof("draws")
	params := Vs_Params {
		camera = {2 / across, 2 / up, 0, 0},
	}
	for layer in Layer {
		first := int(layer) * MAX_MESHES
		if starts[first] == starts[first + MAX_MESHES] do continue
		sg.apply_pipeline(pipelines[PASS_OF[layer]])
		sg.apply_uniforms(UB_vs_params, {&params, size_of(params)})
		for id in 0 ..< len(meshes) {
			from := starts[first + id]
			n := starts[first + id + 1] - from
			if n == 0 do continue
			bindings.vertex_buffer_offsets[1] = i32(from * size_of(Instance))
			sg.apply_bindings(bindings)
			sg.draw(meshes[id].first, meshes[id].count, n)
			draw_calls += 1
		}
	}
}

// Orders what was put by layer and shape, and hands it to the GPU.
@(private = "file")
sort_and_upload :: proc(starts, next: ^[KEYS + 1]u32) {
	prof("sort_and_upload")
	starts^ = {}
	for k in keys[:waiting_count] do starts[k + 1] += 1
	for k in 1 ..= KEYS do starts[k] += starts[k - 1]
	next^ = starts^
	for item, i in waiting[:waiting_count] {
		sorted[next[keys[i]]] = item
		next[keys[i]] += 1
	}
	if waiting_count > 0 {
		size := uint(waiting_count) * size_of(Instance)
		sg.write_buffer_transient({src = {data = {&sorted, size}}, dst = {buffer = bindings.vertex_buffers[1]}, size = size})
	}
	waiting_count = 0
}

// A colour as the shader's light works with it, from the usual kind.
linear :: proc(hex: u32, alpha: f32 = 1) -> (out: Color) {
	out[3] = alpha
	for i in 0 ..< 3 {
		c := f32((hex >> uint(16 - 8 * i)) & 255) / 255
		out[i] = c / 12.92 if c < 0.04045 else math.pow((c + 0.055) / 1.055, 2.4)
	}
	return
}

// ---------- Flat things for the menus ----------

// A rectangle with round corners, around the middle of `at`.
rounded :: proc(layer: Layer, at: Place, w, h, r: f32, hex: u32) {
	// A radius past half the smaller side would fold the corner discs through the
	// middle and the shape turns into a bone; clamp it to a stadium instead.
	rad := min(r, w / 2, h / 2)
	color := linear(hex)
	if w > 2 * rad do put(layer, shape.square, scaled(at, w - 2 * rad, h, 1), color)
	if h > 2 * rad do put(layer, shape.square, scaled(at, w, h - 2 * rad, 1), color)
	for x in SIDES do for y in SIDES {
		put(layer, shape.disc, scaled(moved(at, x * (w / 2 - rad), y * (h / 2 - rad)), rad, rad, 1), color)
	}
}

text_width :: proc(chars: string, size: f32) -> (width: f32) {
	for i in 0 ..< len(chars) do width += glyphs[capital(chars[i])].width * size
	return
}

// Capitals `size` tall, with their middle at `at`. Small letters come out as capitals.
text :: proc(layer: Layer, at: Place, chars: string, size: f32, hex: u32) {
	color := linear(hex)
	x := -text_width(chars, size) / 2
	for i in 0 ..< len(chars) {
		glyph := glyphs[capital(chars[i])]
		if glyph.drawn do put(layer, glyph.mesh, scaled(moved(at, x, -size / 2), size, size, 1), color)
		x += glyph.width * size
	}
}

@(private = "file")
capital :: proc(ch: u8) -> u8 {
	if ch >= 'a' && ch <= 'z' do return ch - 32
	return ch & 127
}

// "before", a number and "after" as one text. It lasts until the end of the frame.
join :: proc(before: string, n: int, after := "", base: u32 = 10) -> string {
	@(static) buffers: [16][dynamic; 48]u8
	@(static) last: int
	last = (last + 1) % len(buffers)
	out := &buffers[last]
	clear(out)
	append(out, before)
	rules.put_number(out, u32(n), base)
	append(out, after)
	return string(out[:])
}
