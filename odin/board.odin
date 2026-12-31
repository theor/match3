package game

// Draws a rules.State and animates what each move did. A port of src/view.ts and src/hints.ts.
// It never decides anything about the game, so frame rate and cosmetic randomness can't affect a replay.

import "core:math"
import "rules"

@(private = "file")
TICK :: 0.04
@(private = "file")
GOLD := []u32{0xfff3b0, 0xffd23f, 0xffffff}
@(private = "file")
FIRE := []u32{0xfff3b0, 0xffb02e, 0xff6a2b}
@(private = "file")
SPLINTERS := []u32{0xb07a45, 0xd09a5e, 0x8a5a30}
@(private = "file")
SHARDS := []u32{ICE_COLOR, 0x7cc8f5, 0xffffff}
@(private = "file")
WATER := []u32{0x4cc3ff, 0x9fd8ff, 0xffffff}
@(private = "file")
SHELL := []u32{0xf6efff, 0xffffff}

@(private = "file")
Point :: [2]f32

@(private = "file")
View :: struct {
	tile:       rules.Tile,
	at:         Point,
	z:          f32,
	wide, tall: f32,
	turn:       f32,
	face:       Face, // only for animals
	ice:        f32, // how big its ice is, or 0
	hint:       rules.Kind, // what its group would leave behind
	beat:       f32,
}

// A free animal, tumbling out of view. It never holds up the game.
@(private = "file")
Leaper :: struct {
	face:      Face,
	at, speed: Point,
	spin:      f32,
	size, age: f32,
	chick:     bool, // not an animal, but a chick that was rescued
}

@(private = "file")
Gather :: struct {
	from, to: Point,
}
@(private = "file")
Pop :: struct {
	side: f32,
}
@(private = "file")
Thaw :: struct {}
@(private = "file")
Shake :: struct {}
@(private = "file")
Become :: struct {
	tile: rules.Tile,
}
@(private = "file")
Appear :: struct {}
@(private = "file")
Drop :: struct {
	from, to: f32,
}
@(private = "file")
Land :: struct {}
@(private = "file")
Slide :: struct {
	from, to: Point,
	lift:     f32, // how high it is carried on the way
}
@(private = "file")
Refuse :: struct {}
@(private = "file")
Rescue :: struct {}
// The radius of the blowtorch's ring of flame, in cells.
@(private = "file")
HEAT_REACH :: 2.5
@(private = "file")
Streak :: struct {
	at:     Point,
	across: bool,
	puffs:  f32,
}
@(private = "file")
Burst :: struct {
	at:    Point,
	kind:  rules.Kind,
	reach: f32, // how many cells out it was felt
	puffs: f32,
}
// A booster, or something it throws, on its way. It is only for show.
@(private = "file")
Flight :: struct {
	from, to: Point,
	mesh:     Mesh_Id,
	size:     f32,
	spin:     f32, // half turns on the way
	tilt:     f32, // how far it rocks to and fro
	lean:     f32, // how far round it is held
	arc:      f32, // how high it swings
	wobble:   f32, // how far it weaves from side to side
	trail:    Trail,
	lands:    bool, // it hits hard
	puffs:    f32,
}
// What it leaves behind it.
@(private = "file")
Trail :: enum u8 {
	None,
	Sparks,
	Fire,
	Drops,
}
@(private = "file")
Popup :: struct {
	at:    Point,
	chars: string,
}

@(private = "file")
Tween :: struct {
	t:        f32, // below zero while it waits
	duration: f32,
	id:       u32, // the tile it moves, if any
	free:     bool, // the move doesn't wait for it
	begun:    bool,
	what:     union {
		Gather,
		Pop,
		Thaw,
		Shake,
		Become,
		Appear,
		Drop,
		Land,
		Slide,
		Refuse,
		Rescue,
		Streak,
		Burst,
		Flight,
		Popup,
	},
}

// The parts of a move, in the order they are shown.
@(private = "file")
Step :: enum u8 {
	Transform,
	Clear,
	Create,
	Fall,
	Rescue, // and back to Fall, if there were any
	Shuffle,
	Done,
}

state: rules.State
speed: f32 = 1

@(private = "file")
views: [dynamic; 2 * rules.MAX_CELLS]View
@(private = "file")
leapers: [dynamic; rules.MAX_CELLS]Leaper
@(private = "file")
Tweens :: [dynamic; 1024]Tween
@(private = "file")
tweens, running: Tweens
@(private = "file")
events: rules.Log
@(private = "file")
step: Step = .Done
@(private = "file")
shuffled_ago: f32 = 99 // seconds since the last shuffle began
@(private = "file")
falls: int // how many times the tiles have fallen already in this move
@(private = "file")
hints_age: f32

// How hard the last blasts shake the board, in cells, and how long everything still stands still before a big one.
@(private = "file")
jolt, hold: f32
@(private = "file")
MOST_JOLT :: 0.22
@(private = "file")
merging, struck: bool // whether this move merges boosters, and whether their first blast has begun

// After a win, the moves left over become rockets. That happens on a copy of the board, so the real one stays as it was won.
@(private = "file")
party: rules.State
@(private = "file")
party_rockets, party_shown: int
party_age: f32 // in seconds. 0 if there is no party.

// Shows a new game at once, dropping any animation still running.
board_reset :: proc(new_state: rules.State) {
	state = new_state
	clear(&views)
	clear(&leapers)
	clear(&tweens)
	clear(&events)
	clear(&bits)
	clear(&sparks)
	step = .Done
	jolt, hold = 0, 0
	shuffled_ago = 99
	merging, struck = false, false
	party_age, party_rockets, party_shown = 0, 0, 0
	for i in 0 ..< rules.count(&state) do if state.cells[i].kind != .None do add_view(state.cells[i], spot(i))
	show_hints()
}

board_busy :: proc() -> bool {
	return step != .Done || blocked()
}

// Plays a tap, or shakes the tile if it does nothing. Returns whether it was a move.
board_tap :: proc(index: int) -> bool {
	prof("board_tap")
	clear(&events)
	merging = false
	if rules.can_tap(&state, index) && rules.is_booster(state.cells[index]) {
		group := rules.group_at(&state, index)
		merging = len(group.cells) > 1
	}
	struck = false
	if rules.play(&state, index, &events) {
		for &v in views do v.hint = .None
		step = .Transform
		begin_step()
		return true
	}
	if state.cells[index].kind != .None do start(0.25, Refuse{}, state.cells[index].id, free = true)
	return false
}

// Turns the moves left over into rockets and sets them off. Returns false if there is nothing to show, or no more.
board_celebrate :: proc() -> bool {
	if calm || party_age > 0 || state.status != .Won || state.moves_left == 0 do return false
	party = state
	animals: [dynamic; rules.MAX_CELLS]u8
	for i in 0 ..< rules.count(&party) do if party.cells[i].kind == .Animal && !party.cells[i].frozen do append(&animals, u8(i))
	MOST_ROCKETS :: 10
	rockets: [dynamic; MOST_ROCKETS]u8
	clear(&events)
	for len(animals) > 0 && len(rockets) < min(MOST_ROCKETS, int(state.moves_left)) {
		k := below(len(animals))
		cell := animals[k]
		unordered_remove(&animals, k)
		append(&rockets, cell)
		tile := &party.cells[cell]
		tile.kind = .Rocket_H if below(2) == 0 else .Rocket_V
		append(&events, rules.Event{.Transformed, u32(cell), transmute(u32)tile^, 0})
	}
	if len(rockets) == 0 do return false
	party_rockets = len(rockets)
	party_age = 0.001
	merging = false
	rules.celebrate(&party, rockets[:], &events)
	step = .Transform
	begin_step()
	return true
}

// For the header: the moves count down as they turn into rockets.
board_moves_left :: proc() -> int {
	left := int(state.moves_left)
	return left - left * party_shown / party_rockets if party_rockets > 0 else left
}

// How clearly to show that the board is being shuffled, from 0 to 1.
board_shuffling :: proc() -> f32 {
	SHOWN :: 1.8
	return clamp(min(shuffled_ago / 0.15, (SHOWN - shuffled_ago) / 0.3), 0, 1)
}

// For the header: a chick only counts once it has been seen to land.
board_chicks_left :: proc() -> (left: int) {
	for v in views do if v.tile.kind == .Chick do left += 1
	return
}

// The tile that is seen at a place, wherever it is falling to. 0 if there is none.
board_tile_at :: proc(x, y: f32) -> u32 {
	for v in views do if abs(v.at.x - x) <= 0.5 && abs(v.at.y - y) <= 0.5 do return v.tile.id
	return 0
}

// Where that tile is by the rules. Not ok if it is gone.
board_cell_of :: proc(id: u32) -> (cell: int, ok: bool) {
	if id != 0 do for i in 0 ..< rules.count(&state) do if state.cells[i].kind != .None && state.cells[i].id == id do return i, true
	return
}

board_update :: proc(now: f64, real_dt: f32) {
	prof("board_update")
	dt := real_dt * speed
	for &v in views do if v.tile.kind == .Animal do idle(&v.face, now)
	if hold > 0 {
		hold -= dt
		return
	}
	hints_age += dt
	shuffled_ago += dt
	jolt *= math.exp(-7 * dt)
	if party_age > 0 do party_age += dt

	// Tweens start others while they run, so the list is rebuilt.
	was_busy := board_busy()
	running = tweens
	clear(&tweens)
	for &tw in running {
		tw.t += dt
		if tw.t >= 0 {
			k := min(1, tw.t / tw.duration) if tw.duration > 0 else 1
			if !tw.begun do on_start(&tw)
			tw.begun = true
			on_move(&tw, k)
			if k >= 1 {
				on_finish(&tw)
				continue
			}
		}
		append(&tweens, tw)
	}
	for step != .Done && !blocked() {
		if step == .Rescue && falls_again() {
			falls += 1
			step = .Fall
		} else do step = Step(int(step) + 1)
		begin_step()
	}
	if was_busy && !board_busy() do show_hints()

	for i := 0; i < len(leapers); {
		leapers[i].age += dt
		if leapers[i].age >= 0.7 do unordered_remove(&leapers, i)
		else do i += 1
	}
	{
		prof("update_particles")
		update_particles(&bits, dt)
		update_particles(&sparks, dt)
	}
}

@(private = "file")
falls_again :: proc() -> bool {
	total := 0
	for e in events do if e.kind == .Fall_Begin do total += 1
	return total > falls + 1
}

@(private = "file")
blocked :: proc() -> bool {
	for tw in tweens do if !tw.free do return true
	return false
}

// Marks each group big enough to make a booster: every animal in it holds the booster.
@(private = "file")
show_hints :: proc() {
	prof("show_hints")
	for &v in views do v.hint = .None
	hints_age = 0
	if state.status != .Playing do return
	seen: [rules.MAX_CELLS]bool
	groups := 0
	for i in 0 ..< rules.count(&state) {
		if state.cells[i].kind != .Animal || seen[i] do continue
		group := rules.group_at(&state, i)
		for c in group.cells do seen[c] = true
		leaves := rules.group_leaves(&state, &group)
		if leaves == .None do continue
		for c in group.cells do if !state.cells[c].frozen {
			v := find(state.cells[c].id)
			if v == nil do continue
			v.hint = leaves
			v.beat = f32(groups) * 0.37 // groups side by side bounce at different moments
		}
		groups += 1
	}
}

// ---------- The parts of a move ----------

@(private = "file")
begin_step :: proc() {
	prof("begin_step")
	if step == .Transform do falls = 0
	order, fall := 0, -1
	carry := Carry{} // whose hits the events that follow are
	swallowing: bool
	// How many ticks later than the rules say each cell is reached. What it sets off waits as long.
	later: [rules.MAX_CELLS]int
	for e, n in events do #partial switch e.kind {
	case .Transformed:
		tile := transmute(rules.Tile)e.b
		// A repainted animal and a hatched egg change after what caused it, the rest before anything pops.
		late := tile.kind == .Animal || tile.kind == .Chick
		if step != (.Clear if late else .Transform) do continue
		wait := order * 2 if party_age > 0 else order
		if tile.kind == .Animal && carry.kind == .Paintbrush {
			wait = later[e.a] // when the brush gets there
		} else if tile.kind == .Chick {
			wait = order + 4
		} else if v := find(tile.id); v != nil && v.tile.kind == .Gift {
			// The box rocks before it opens.
			start(0.32, Refuse{}, tile.id, wait = wait)
			wait += 8
		}
		start(0.2, Become{tile}, tile.id, wait = wait)
		order += 1
	case .Cleared:
		if step != .Clear do continue
		if swallowing {
			if v := find(e.a); v != nil do start(0.3, Gather{v.at, carry.from}, e.a)
			continue
		}
		wait := carried(&carry, spot(int(e.b)), int(e.c))
		later[e.b] = wait - int(e.c)
		clear_tile(e, later[e.b])
	case .Thawed:
		if step != .Clear do continue
		wait := carried(&carry, spot(int(e.b)), int(e.c))
		later[e.b] = wait - int(e.c)
		start(0.14, Thaw{}, e.a, wait = wait)
	case .Black_Hole:
		if step != .Clear do continue
		swallowing = true
		carry = {from = spot(int(e.a))}
		start(0.35, Burst{carry.from, .None, 1.5, 0})
	case .Finale:
		if step != .Clear do continue
		// Three rings of it, one after another.
		for i in 0 ..< 3 {
			start(0.5, Burst{spot(int(e.a)), .Disco, 0, 0}, wait = i * 4)
		}
	case .Blast:
		if step != .Clear do continue
		swallowing = false
		at := spot(int(e.b))
		kind := rules.Kind(e.a)
		carry = {kind = kind, from = at, last = at, first = int(e.c), base = later[e.b]}
		wait := int(e.c) + carry.base
		#partial switch kind {
		case .Rocket_H:
			start(f32(state.width) * TICK, Streak{at = at, across = true}, wait = wait)
		case .Rocket_V:
			start(f32(state.height) * TICK, Streak{at = at}, wait = wait)
		case .Blowtorch:
			// The torch turns once on the spot, and a ring of its flame spreads over what it melts.
			start(0.45, Flight{from = at, to = at, mesh = shape.blowtorch, size = 1.3, spin = 2}, wait = wait)
			start(0.45, Burst{at = at, kind = kind, reach = HEAT_REACH}, wait = wait)
		case:
			wait = set_off(&carry, n, &later, wait)
			start(0.4 if kind == .Disco else 0.25, Burst{at, kind, reach_of(n, at), 0}, wait = wait)
		}
	case .Swapped:
		if step != .Clear do continue
		if v := find(e.a); v != nil {
			// The tornado picks them up row by row, one column over and the other under.
			to := spot(int(e.b))
			start(0.55, Slide{v.at, to, 0.7 if to.x > v.at.x else -0.7}, e.a, wait = int(to.y) * 3)
		}
	case .Moves_Given:
		if step != .Clear do continue
		at := spot(int(e.a))
		// The hourglass rises and turns over.
		start(0.6, Flight{from = at, to = at + {0, 1.2}, mesh = shape.hourglass, size = 1.3, spin = 2, trail = .Sparks})
		start(0.9, Popup{at, "*5"} /* reads +5, see the font */, wait = 8, free = true)
	case .Created:
		if step != .Create do continue
		tile := transmute(rules.Tile)e.b
		at := spot(int(e.a))
		add_view(tile, at)
		spray(&sparks, at.x, at.y, GOLD, 22, speed = 6, size = 0.36, life = 0.7, gravity = 0)
		start(0.2, Appear{}, tile.id)
	case .Fall_Begin:
		fall += 1
	case .Rescued:
		// The genie carries a chick home during the blast, before anything falls.
		if step == .Rescue && fall == falls do start(0.3, Rescue{}, e.a)
		if step == .Clear && fall < 0 do start(0.3, Rescue{}, e.a, wait = carried(&carry, spot(int(e.b)), 1))
	case .Moved:
		if step == .Fall && fall == falls do drop(e.a, int(e.b))
	case .Spawned:
		if step != .Fall || fall != falls do continue
		tile := transmute(rules.Tile)e.a
		add_view(tile, {spot(int(e.b)).x, f32(e.c)})
		drop(tile.id, int(e.b))
	case .Shuffle_Begin:
		if step == .Shuffle do shuffled_ago = 0
	case .Shuffled:
		// After a moment to read why.
		if step != .Shuffle do continue
		if v := find(e.a); v != nil do start(0.45, Slide{from = v.at, to = spot(int(e.b))}, e.a, wait = 12)
	case .Rocket_Given:
		if step != .Shuffle do continue
		tile := transmute(rules.Tile)e.b
		start(0.3, Become{tile}, tile.id, wait = 24)
	case .Rewound:
		if step != .Transform do continue
		// The board goes back the way it was: every tile of it pops in again.
		clear(&tweens)
		clear(&views)
		for i in 0 ..< rules.count(&state) do if state.cells[i].kind != .None {
			add_view(state.cells[i], spot(i))
			views[len(views) - 1].wide = 0.01
			views[len(views) - 1].tall = 0.01
			start(0.3, Appear{}, state.cells[i].id, wait = 8 + (state.height - 1 - i / state.width) * 3)
		}
		middle := Point{f32(state.width - 1), f32(state.height - 1)} / 2
		start(0.7, Flight{from = middle, to = middle, mesh = shape.rewind, size = 3, spin = -4})
		start(0.7, Burst{middle, .Rewind, f32(max(state.width, state.height)), 0})
	}
}

// What a booster throws, and how far it has got.
@(private = "file")
Carry :: struct {
	kind:       rules.Kind,
	from, last: Point,
	first:      int, // the tick it went off
	base:       int, // ticks everything it does is late
	count:      int, // how many it has sent
}

// Starts what a booster shows of itself as it goes off. `n` is its Blast event.
// Returns when it is felt where it stands.
@(private = "file")
set_off :: proc(c: ^Carry, n: int, later: ^[rules.MAX_CELLS]int, wait: int) -> int {
	at := c.from
	#partial switch c.kind {
	case .Dynamite:
		// The fuse burns first, and everything it breaks waits for it.
		FUSE :: 12
		start(FUSE * TICK, Flight{from = at, to = at, mesh = shape.dynamite, size = 1.3, tilt = 0.25, trail = .Fire}, wait = wait)
		c.base += FUSE
		return wait + FUSE
	case .Boomerang:
		// Out to the top left, clockwise round the rim, and home.
		rim := rim_cells()
		last := at
		for cell, k in rim {
			start(STEP * TICK, Flight{from = last, to = spot(int(cell)), mesh = shape.boomerang, size = 1.3, spin = 2, trail = .Sparks}, wait = wait + LEAD + k * STEP)
			last = spot(int(cell))
		}
		start(LEAD * TICK, Flight{from = at, to = spot(int(rim[0])), mesh = shape.boomerang, size = 1.3, spin = 4}, wait = wait)
		start(LEAD * TICK, Flight{from = last, to = at, mesh = shape.boomerang, size = 1.3, spin = 4, arc = 1}, wait = wait + LEAD + len(rim) * STEP)
	case .Paintbrush:
		// The brush goes over its cells a row at a time, there and back, from the top.
		cells: [dynamic; rules.MAX_CELLS]u8
		color: u32
		for e in events[n + 1:] {
			if e.kind == .Blast do break
			if e.kind != .Transformed do continue
			color = (transmute(rules.Tile)e.b).color
			append(&cells, u8(e.a))
		}
		along :: proc(cell: u8) -> int {
			x, row := int(cell) % state.width, state.height - 1 - int(cell) / state.width
			return row * state.width + (x if row % 2 == 0 else state.width - 1 - x)
		}
		for i in 1 ..< len(cells) do for k := i; k > 0 && along(cells[k]) < along(cells[k - 1]); k -= 1 {
			cells[k], cells[k - 1] = cells[k - 1], cells[k]
		}
		DAB :: 4
		// Held bristles down, so it is the tip that is on the cell.
		GRIP :: Point{0.35, 0.55}
		last := at
		for cell, k in cells {
			start(DAB * TICK, Flight{from = last, to = spot(int(cell)) + GRIP, mesh = shape.paintbrush[color], size = 2.1, lean = 2.55, tilt = 0.35, arc = 0.5}, wait = wait + k * DAB)
			later[cell] = wait + (k + 1) * DAB
			last = spot(int(cell)) + GRIP
		}
	case .RainCloud:
		// The cloud drifts over the board, and rains where it is.
		top := f32(state.height) - 0.4
		start(f32((state.width + 2) * DRIFT) * TICK, Flight{from = {-1, top}, to = {f32(state.width), top}, mesh = shape.raincloud, size = 2, trail = .Drops}, wait = wait)
	case .Tornado:
		// Over to the column it swaps with, and back.
		for e in events[n + 1:] {
			if e.kind == .Blast do break
			if e.kind != .Swapped || spot(int(e.b)).x == at.x do continue
			middle := f32(state.height - 1) / 2
			near, far := Point{at.x, middle}, Point{spot(int(e.b)).x, middle}
			start(0.4, Flight{from = near, to = far, mesh = shape.tornado, size = 2.5, tilt = 0.2, trail = .Sparks})
			start(0.4, Flight{from = far, to = near, mesh = shape.tornado, size = 2.5, tilt = 0.2, trail = .Sparks}, wait = 10)
			break
		}
	case .Genie:
		// The lamp rises and sways while its wishes fly.
		start(1, Flight{from = at, to = at + {0, 0.8}, mesh = shape.genie, size = 1.6, tilt = 0.3, trail = .Sparks}, wait = wait)
	}
	return wait
}

@(private = "file")
STEP :: 3 // ticks the boomerang takes for each cell
@(private = "file")
LEAD :: 6 // ticks it takes to get out to the rim, and back
@(private = "file")
DRIFT :: 4 // ticks the cloud takes for each column

// The cells of the rim in the order the boomerang hits them.
@(private = "file")
rim_cells :: proc() -> (rim: [dynamic; rules.MAX_CELLS]u8) {
	w, h := state.width, state.height
	add :: proc(rim: ^[dynamic; rules.MAX_CELLS]u8, i: int) {
		if i not_in state.holes do append(rim, u8(i))
	}
	for x in 0 ..< w do add(&rim, (h - 1) * w + x)
	for y := h - 2; y >= 0; y -= 1 do add(&rim, y * w + w - 1)
	for x := w - 2; x >= 0; x -= 1 do add(&rim, x)
	for y in 1 ..< h - 1 do add(&rim, y * w)
	return
}

// When a cell that the rules hit at `tick` is reached, sending whatever has to reach it.
@(private = "file")
carried :: proc(c: ^Carry, to: Point, tick: int) -> int {
	wait := tick + c.base
	#partial switch c.kind {
	case .BeeSwarm:
		// One bee after another, weaving.
		FLIGHT :: 16
		leaves := c.base + c.count * 4
		c.count += 1
		start(FLIGHT * TICK, Flight{from = c.from, to = to, mesh = shape.bees, size = 1, arc = 1, wobble = 0.7}, wait = leaves)
		return leaves + FLIGHT
	case .Genie:
		FLIGHT :: 12
		leaves := c.base + c.count
		c.count += 1
		start(FLIGHT * TICK, Flight{from = c.from + {0, 0.8}, to = to, mesh = shape.sparkle, size = 0.9, spin = 6, arc = 1.5, wobble = 0.4, trail = .Sparks}, wait = leaves)
		return leaves + FLIGHT
	case .MeteorShower:
		// Far enough apart to see each one come down.
		FALL :: 14
		leaves := c.base + (tick - c.first) * 3
		start(FALL * TICK, Flight{from = to + {-3, 8}, to = to, mesh = shape.meteor, size = 1.5, trail = .Fire, lands = true}, wait = leaves)
		return leaves + FALL
	case .Boomerang:
		// The rules count a tick for each cell of the rim, in order.
		return c.base + c.first + LEAD + (tick - c.first + 1) * STEP
	case .Parade:
		// The flag hops from one to the next, and each jumps as it arrives.
		HOP :: 3
		leaves := c.base + c.count * HOP
		c.count += 1
		start(HOP * TICK, Flight{from = c.last, to = to, mesh = shape.parade[parade_color(to)], size = 1.4, tilt = 0.3, arc = 0.5}, wait = leaves)
		c.last = to
		return leaves + HOP
	case .RainCloud:
		return c.base + int(to.x + 1) * DRIFT + 2
	}
	return wait
}

// The colour of the animal the parade is coming for.
@(private = "file")
parade_color :: proc(at: Point) -> int {
	for v in views do if v.tile.kind == .Animal && v.at == at do return int(v.tile.color)
	return 0
}

// How far from `at`, in cells, the blast that is event `n` was felt.
@(private = "file")
reach_of :: proc(n: int, at: Point) -> (reach: f32) {
	for e in events[n + 1:] {
		if e.kind == .Blast do break
		if e.kind != .Cleared && e.kind != .Thawed do continue
		off := spot(int(e.b)) - at
		reach = max(reach, abs(off.x), abs(off.y))
	}
	return
}

@(private = "file")
start :: proc(duration: f32, what: type_of(Tween{}.what), id: u32 = 0, wait := 0, free := false) {
	append(&tweens, Tween{t = -TICK * f32(wait), duration = duration, id = id, free = free, what = what})
}

@(private = "file")
clear_tile :: proc(e: rules.Event, later := 0) {
	v := find(e.a)
	if v == nil || v.tile.kind == .Chick do return // a chick leaves by its own leap
	if v.tile.kind == .Animal do for other in events do if other.kind == .Created {
		// A big group rushes together to become the booster.
		start(0.18, Gather{v.at, spot(int(other.a))}, e.a)
		return
	}
	v.face.scared = e.c > 0
	start(0.12, Pop{away_from_blast(v.at)}, e.a, wait = int(e.c) + later)
}

// Which way to jump: away from the nearest blast, or either way if there is none beside it.
@(private = "file")
away_from_blast :: proc(at: Point) -> f32 {
	nearest := max(f32)
	dx: f32
	for e in events do if e.kind == .Blast {
		off := at - spot(int(e.b))
		distance := off.x * off.x + off.y * off.y
		if distance >= nearest do continue
		nearest = distance
		dx = off.x
	}
	if dx == 0 do return SIDES[below(2)]
	return math.sign(dx)
}

@(private = "file")
drop :: proc(id: u32, index: int) {
	v := find(id)
	if v == nil do return
	to := spot(index).y
	start(0.13 * math.sqrt(max(0, v.at.y - to)), Drop{v.at.y, to}, id)
}

// ---------- Tweens ----------

@(private = "file")
on_start :: proc(tw: ^Tween) {
	#partial switch w in tw.what {
	case Become:
		if v := find(tw.id); v != nil {
			if v.tile.kind == .Gift && w.tile.kind != .Gift {
				spray(&bits, v.at.x, v.at.y, TILE_COLORS[:], 30, speed = 7, size = 0.2, long = 1.8, life = 0.8)
			}
			if w.tile.kind == .Animal do spray(&bits, v.at.x, v.at.y, TILE_COLORS[w.tile.color:][:1], 10, speed = 3, size = 0.2, life = 0.5)
			if w.tile.kind == .Chick do spray(&bits, v.at.x, v.at.y, SHELL, 14, speed = 4, size = 0.2, life = 0.6)
			v.tile = w.tile
			v.ice = 1 if w.tile.frozen else 0
			if w.tile.kind == .Animal {
				v.face = new_face(int(w.tile.color))
				v.face.frozen = w.tile.frozen
			}
			if party_age > 0 {
				party_shown += 1
				spray(&sparks, v.at.x, v.at.y, GOLD, 10, speed = 5, size = 0.36, life = 0.5, gravity = 0)
			}
		}
	case Streak:
		strike(0.03 if party_age > 0 else 0.06, 12)
	case Burst:
		burst_start(w)
	}
}

@(private = "file")
burst_start :: proc(w: Burst) {
	x, y := w.at.x, w.at.y
	#partial switch w.kind {
	case .Disco:
		strike(0.12, 30)
		spray(&sparks, x, y, TILE_COLORS[:], 80, speed = 15, size = 0.55, life = 1, gravity = 2)
	case .Bomb, .Dynamite:
		strike(0.12, 30)
		spray(&bits, x, y, FIRE, 34, speed = 5 + 4 * w.reach, size = 0.26, gravity = 5)
		spray(&sparks, x, y, GOLD, 18, speed = 13, size = 0.5, life = 0.5, gravity = 0)
	case .Parade:
		spray(&bits, x, y, TILE_COLORS[:], 40, speed = 9, size = 0.2, long = 1.8, life = 0.9)
	case .Tornado:
		for row in 0 ..< state.height do spray(&sparks, x, f32(row), WATER, 8, speed = 5, size = 0.35, life = 0.5, gravity = 0)
	case .Rewind:
		spray(&sparks, x, y, WATER, 40, speed = 8, size = 0.5, life = 0.6, gravity = 0, spread = w.reach / 2)
	case .Genie:
		spray(&sparks, x, y, GOLD, 30, speed = 5, size = 0.45, life = 0.8, gravity = -3)
	case .BeeSwarm, .MeteorShower, .Boomerang, .Paintbrush:
		spray(&sparks, x, y, GOLD, 8, speed = 4, size = 0.3, life = 0.4, gravity = 0)
	}
}

// A blast is felt: the board shakes, and so does a phone. Merging boosters hit twice as hard, after a moment of standing still.
@(private = "file")
strike :: proc(strength: f32, milliseconds: int) {
	if calm do return
	jolt = min(MOST_JOLT, jolt + strength * (2 if merging else 1))
	first := merging && !struck
	struck = true
	if first do hold = 0.08
	platform_buzz(60 if first else milliseconds)
}

@(private = "file")
on_move :: proc(tw: ^Tween, k: f32) {
	if s, ok := &tw.what.(Streak); ok { 	// three puffs per cell, whatever the frame rate
		reach := f32(state.width if s.across else state.height)
		puffs := math.floor(k * reach * 3) - s.puffs
		s.puffs += puffs
		if puffs > 0 do for p in streak_ends(s^, k) {
			spray(&sparks, p.x, p.y, FIRE, int(puffs * 2), speed = 2.5, size = 0.42, life = 0.55, gravity = 2)
		}
		return
	}
	if b, ok := &tw.what.(Burst); ok && b.kind == .Blowtorch {
		// Flames all round the ring as it spreads.
		due := math.floor(k * tw.duration / TICK) - b.puffs
		b.puffs += due
		if due <= 0 do return
		r := b.reach * k * (2 - k)
		for i in 0 ..< 16 {
			a := f32(i) * math.TAU / 16 + k * 2
			spray(&sparks, b.at.x + r * math.cos(a), b.at.y + r * math.sin(a), FIRE, int(due), speed = 1, size = 0.4, life = 0.4, gravity = 2)
		}
		return
	}
	if f, ok := &tw.what.(Flight); ok {
		// Puffs by the tick, whatever the frame rate.
		due := math.floor(k * tw.duration / TICK) - f.puffs
		f.puffs += due
		if due <= 0 do return
		p, n := flight_at(f^, k), int(due)
		switch f.trail {
		case .None:
		case .Sparks:
			spray(&sparks, p.x, p.y, GOLD, n * 2, speed = 1.5, size = 0.3, life = 0.4, gravity = 0)
		case .Fire:
			spray(&bits, p.x, p.y, FIRE, n * 3, speed = 2, size = 0.18, life = 0.35, gravity = 0)
		case .Drops:
			// From under the cloud all the way down.
			for _ in 0 ..< n * 4 {
				spray(&bits, p.x, between(-0.5, p.y - 0.5), WATER, 1, speed = 0.3, size = 0.09, life = 0.25, gravity = 16, long = 3, spread = 0.5)
			}
		}
		return
	}
	v := find(tw.id)
	if v == nil do return
	#partial switch w in tw.what {
	case Gather:
		v.at = w.from + (w.to - w.from) * k * k
		v.z = 0.1
		v.wide = 1 - 0.4 * k * k
		v.tall = v.wide
		v.face.pose = REST
		v.face.pose.open = 0.1
	case Pop:
		v.wide = 1 + k * 0.25
		v.tall = v.wide
		v.face.pose = REST // a gasp, just before the pop
		v.face.pose.open = 1 + 0.45 * k
		v.face.pose.tall = 1 + 0.12 * k
	case Thaw:
		v.ice = 1 + k * 0.18
	case Shake:
		shake := math.sin(k * math.PI * 8) * (1 - k)
		v.face.pose = REST
		v.face.pose.tilt = 0 if calm else shake * 0.16
		v.face.pose.open = min(1, 0.1 + k * 1.5)
		v.face.pose.ear_l, v.face.pose.ear_r = shake * 0.3, -shake * 0.3
	case Become:
		v.wide = 0.5 + 0.5 * ease_out_back(k)
		v.tall = v.wide
	case Appear:
		v.wide = max(0.01, ease_out_back(k))
		v.tall = v.wide
	case Drop:
		v.at.y = w.from + (w.to - w.from) * k * k
	case Land:
		squash := math.sin(k * math.PI) * 0.12
		v.wide, v.tall = 1 + squash, 1 - squash
	case Slide:
		v.at = w.from + (w.to - w.from) * k * k * (3 - 2 * k)
		up := math.sin(k * math.PI)
		v.at.y += w.lift * up
		v.z = up * abs(w.lift)
		v.turn = up * w.lift
	case Rescue:
		// Crouches, then jumps out of the board.
		squash := math.sin(k * math.PI) * 0.22
		v.wide, v.tall = 1 + squash, 1 - squash
	case Refuse:
		v.turn = math.sin(k * math.PI * 4) * 0.12 * (1 - k)
	}
}

@(private = "file")
on_finish :: proc(tw: ^Tween) {
	if f, ok := tw.what.(Flight); ok && f.lands {
		spray(&bits, f.to.x, f.to.y, FIRE, 18, speed = 7, size = 0.22, gravity = 6)
		strike(0.07, 15)
		return
	}
	v := find(tw.id)
	if v == nil do return
	color := [1]u32{CRATE_COLOR if v.tile.kind == .Crate else TILE_COLORS[v.tile.color]}
	#partial switch w in tw.what {
	case Gather:
		spray(&bits, w.from.x, w.from.y, color[:], 6, speed = 3, size = 0.2)
		remove_view(tw.id)
	case Pop:
		if v.tile.kind == .Animal do append(
			&leapers,
			Leaper {
				face = v.face,
				at = v.at,
				speed = {w.side * between(1.5, 3.5), between(4.2, 6.2)},
				spin = 0 if calm else -w.side * between(3, 7),
				size = v.wide,
			},
		)
		if v.tile.kind == .Crate {
			spray(&bits, v.at.x, v.at.y, SPLINTERS, 20, speed = 6, size = 0.17, long = 2.8, life = 0.75, gravity = 13, spread = 0.4)
		} else {
			spray(&bits, v.at.x, v.at.y, color[:], 16, speed = 6, size = 0.26, life = 0.75)
			spray(&sparks, v.at.x, v.at.y, GOLD, 5, speed = 5, size = 0.38, life = 0.55, gravity = 0)
		}
		remove_view(tw.id)
	case Thaw:
		v.ice = 0
		v.face.frozen = false
		spray(&bits, v.at.x, v.at.y, SHARDS, 24, speed = 6, size = 0.2, long = 1.8, life = 0.75, gravity = 12, spread = 0.45)
		spray(&sparks, v.at.x, v.at.y, SHARDS[:1], 8, speed = 4, size = 0.42, gravity = 0, spread = 0.4)
		start(0.5, Shake{}, tw.id, free = true)
	case Rescue:
		append(
			&leapers,
			Leaper {
				chick = true,
				at    = v.at,
				speed = {-1.2 if v.at.x > f32(state.width - 1) / 2 else 1.2, 7.5},
				spin  = 0 if calm else between(-2, 2),
				size  = 1.25,
			},
		)
		spray(&sparks, v.at.x, v.at.y, GOLD, 30, speed = 8, size = 0.45, life = 0.8, gravity = 0)
		spray(&bits, v.at.x, v.at.y, TILE_COLORS[:], 24, speed = 8, size = 0.2, life = 0.9, long = 1.6)
		if !calm do platform_buzz(30)
		remove_view(tw.id)
	case Drop:
		// The landing squash plays on after the move is over, so it never holds up the next tap.
		start(0.16, Land{}, tw.id, free = true)
	}
}

// ---------- Drawing ----------

// `at_rest` is the middle of the bottom left cell.
board_put :: proc(at_rest: Place, now: f64) {
	prof("board_put")
	board := moved(at_rest, jolt * f32(math.sin(now * 71)), jolt * f32(math.sin(now * 89 + 1)))
	for i in 0 ..< rules.count(&state) do if i not_in state.holes {
		put(.Board, shape.backing, moved(board, spot(i).x, spot(i).y, -1))
	}
	for v in views {
		turn := v.turn
		if v.tile.kind == .Chick {
			put_way_down(board, int(math.round(v.at.x)), now)
			if !calm do turn += 0.07 * f32(math.sin(now * 3.1 + f64(v.at.x)))
		}
		at := scaled(turned(moved(board, v.at.x, v.at.y, v.z), turn), v.wide, v.tall, 1)
		put_tile(.Tiles, v.tile, at)
		if v.hint != .None do put_hint(v, at, now)
		else if v.tile.kind == .Animal do put_face(.Tiles, v.face.kind, v.face.pose, at)
		if v.ice > 0 do put(.Ice, shape.ice, scaled(moved(at, 0, 0, 0.62), v.ice, v.ice, 1))
	}
	for l in leapers {
		t := l.age
		k := t / 0.7
		size := max(0.01, l.size * (1 + 0.25 * math.sin(k * math.PI)) * (1 - k * k * k * k))
		pose := REST
		pose.open = 0.12 // eyes squeezed shut with joy
		pose.ear_l = 0.4 * math.sin(k * 22)
		pose.ear_r = pose.ear_l
		at := moved(board, l.at.x + l.speed.x * t, l.at.y + l.speed.y * t - 10 * t * t, 3)
		at = scaled(turned(at, l.spin * t), size, size, size)
		if l.chick do put(.Free, shape.chick, at)
		else do put_face(.Free, l.face.kind, pose, at)
	}
	for tw in tweens do if tw.t >= 0 {
		k := min(1, tw.t / tw.duration)
		#partial switch w in tw.what {
		case Streak:
			long, thin: f32 = 9, 2.5
			if !w.across do long, thin = thin, long
			for p in streak_ends(w, k) {
				put(.Glow, shape.chip, scaled(moved(board, p.x, p.y, 2), long, thin, 1), linear(0xfff2b0, 0.9 * (1 - k * k)))
			}
		case Burst:
			if w.kind == .Blowtorch {
				size := max(0.1, w.reach * k * (2 - k))
				at := moved(board, w.at.x, w.at.y, 2)
				put(.Glow, shape.disc, scaled(at, size, size, 1), linear(0xff8a1f, 0.45 * (1 - k * k)))
				put(.Glow, shape.ring, scaled(at, size, size, 1), linear(0xff9d1f, 0.95 * (1 - k * k * k)))
				continue
			}
			// The ring is one cell in radius. A black hole and a rewind draw theirs inwards.
			size := 0.2 + k * (6 if w.kind == .Disco else w.reach + 0.9)
			if w.kind == .None || w.kind == .Rewind do size = 0.2 + (1 - k) * (w.reach + 0.9)
			color: u32 = 0xfff2b0
			#partial switch w.kind {
			case .None:
				color = 0x9b5cf0
				put(.Glow, shape.disc, scaled(moved(board, w.at.x, w.at.y, 2), 0.7, 0.7, 1), linear(0x05010f, 0.85 * (1 - k * k)))
			case .RainCloud, .Tornado, .Rewind:
				color = 0x4cc3ff
			}
			put(.Glow, shape.ring, scaled(moved(board, w.at.x, w.at.y, 2), size, size, 1), linear(color, 0.9 * (1 - k)))
		case Flight:
			p := flight_at(w, k)
			turn := w.lean + w.spin * k * math.PI + w.tilt * math.sin(k * math.PI * 4)
			put(.Free, w.mesh, scaled(turned(moved(board, p.x, p.y, 3), turn), w.size, w.size, w.size))
		case Popup:
			at := moved(board, w.at.x, w.at.y + ease_out_back(min(1, k * 2)), 4)
			text(.Free, at, w.chars, 0.9 * (1 - k * k * k), 0xffe75e)
		}
	}
	put_particles(board)
}

@(private = "file")
flight_at :: proc(f: Flight, k: f32) -> Point {
	p := f.from + (f.to - f.from) * k
	p.y += f.arc * math.sin(k * math.PI)
	// Weaves across its way, and still ends where it should.
	off := f.to - f.from
	if long := math.sqrt(off.x * off.x + off.y * off.y); f.wobble > 0 && long > 0 {
		p += Point{-off.y, off.x} / long * (f.wobble * math.sin(k * math.PI * 4) * (1 - k))
	}
	return p
}

// An arrow under the column of a chick, because that is where it has to go.
@(private = "file")
put_way_down :: proc(board: Place, x: int, now: f64) {
	i := rules.ground(&state, x)
	if i < 0 do return
	bounce: f32 = 0 if calm else 0.05 * f32(math.sin(now * 5))
	put(.Free, shape.arrow, scaled(moved(board, f32(x), spot(i).y - 0.62 + bounce, 1), 0.36, 0.36, 1), linear(0xffe75e))
}

// The booster sits low and to one side, because eyes and ears are what tell the animals apart.
// The whole group bounces together, which shows where it begins and ends.
@(private = "file")
put_hint :: proc(v: View, at: Place, now: f64) {
	k := min(1, hints_age / 0.26)
	pop := ease_out_back(k)
	phase := f32(math.mod(now / 1.1 + f64(v.beat), 1))
	// Two quick hops, then a rest.
	hop: f32
	if !calm && phase <= 0.6 do hop = abs(math.sin(phase / 0.3 * math.PI)) * (1 if phase < 0.3 else 0.5)

	small := 1 - 0.07 * k
	put_face(.Tiles, v.face.kind, v.face.pose, scaled(moved(at, -0.03 * k, 0.03 * k + hop * 0.03), small, small, small))

	size := 0.48 * max(0.01, pop) * (1 + hop * 0.06)
	turn := 0 if calm else math.sin(phase * math.PI * 2) * 0.09
	sticker: Mesh_Id
	#partial switch v.hint {
	case .Rocket_H:
		sticker = shape.sticker_rocket
		turn -= 0.35
	case .Bomb:
		sticker = shape.sticker_bomb
	case .Disco:
		sticker = shape.sticker_disco
	case:
		// The boosters with no sticker of their own show themselves, small.
		size *= 1.15
		put_tile(.Tiles, {kind = v.hint, color = v.tile.color}, scaled(turned(moved(at, 0.27, -0.27 + hop * 0.07, 0.7), turn), size, size, size))
		return
	}
	put(.Tiles, sticker, scaled(turned(moved(at, 0.27, -0.27 + hop * 0.07, 0.7), turn), size, size, 1))
}

// A tile without its face or ice.
put_tile :: proc(layer: Layer, tile: rules.Tile, at: Place) {
	switch tile.kind {
	case .None:
	case .Animal:
		put(layer, shape.animal[tile.color], at)
	case .Rocket_H:
		put(layer, shape.rocket, turned(at, math.PI / 2))
	case .Rocket_V:
		put(layer, shape.rocket, at)
	case .Bomb:
		put(layer, shape.bomb, at)
	case .Disco:
		put(layer, shape.disco[tile.color], at)
	case .Crate:
		put(layer, shape.crate, at)
	case .Chick:
		put(layer, shape.chick, at)

	// The boosters behind feature flags, see flags.odin.
	case .Blowtorch:
		put(layer, shape.blowtorch, at)
	case .Dynamite:
		put(layer, shape.dynamite, at)
	case .Hourglass:
		put(layer, shape.hourglass, at)
	case .Gift:
		put(layer, shape.gift, at)
	case .Egg:
		put(layer, shape.egg, at)
	case .Boomerang:
		put(layer, shape.boomerang, at)
	case .Tornado:
		put(layer, shape.tornado, at)
	case .Paintbrush:
		put(layer, shape.paintbrush[tile.color], at)
	case .RainCloud:
		put(layer, shape.raincloud, at)
	case .BeeSwarm:
		put(layer, shape.bees, at)
	case .MeteorShower:
		put(layer, shape.meteor, at)
	case .Genie:
		put(layer, shape.genie, at)
	case .Parade:
		put(layer, shape.parade[tile.color], at)
	case .Rewind:
		put(layer, shape.rewind, at)
	}
}

// ---------- Plumbing ----------

@(private = "file")
spot :: proc(index: int) -> Point {
	return {f32(index % state.width), f32(index / state.width)}
}

@(private = "file")
streak_ends :: proc(s: Streak, k: f32) -> [2]Point {
	far := Point{k * f32(state.width), 0} if s.across else Point{0, k * f32(state.height)}
	return {s.at - far, s.at + far}
}

@(private = "file")
add_view :: proc(tile: rules.Tile, at: Point) {
	v := View {
		tile = tile,
		at   = at,
		wide = 1,
		tall = 1,
	}
	if tile.kind == .Animal {
		v.face = new_face(int(tile.color))
		v.face.frozen = tile.frozen
		if tile.frozen do v.ice = 1
	}
	append(&views, v)
}

@(private = "file")
find :: proc(id: u32) -> ^View {
	if id != 0 do for &v in views do if v.tile.id == id do return &v // ids start at 1
	return nil
}

@(private = "file")
remove_view :: proc(id: u32) {
	for v, i in views do if v.tile.id == id {
		unordered_remove(&views, i)
		return
	}
}

ease_out_back :: proc(k: f32) -> f32 {
	j := k - 1
	return 1 + 2.7 * j * j * j + 1.7 * j * j
}

// For tests: whether every tile of the rules is shown once, at rest in its own cell.
board_settled :: proc() -> bool {
	expected := &party if party_age > 0 else &state
	tiles := 0
	for i in 0 ..< rules.count(expected) {
		tile := expected.cells[i]
		if tile.kind == .None do continue
		tiles += 1
		v := find(tile.id)
		if v == nil || (v.ice > 0) != tile.frozen do return false
		if v.tile.kind != tile.kind || v.tile.color != tile.color do return false
		if tile.kind == .Animal && (v.face.kind != int(tile.color) || v.face.frozen != tile.frozen) do return false
		off := v.at - spot(i)
		if abs(off.x) > 0.001 || abs(off.y) > 0.001 do return false
	}
	return tiles == len(views)
}
