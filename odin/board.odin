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
}
@(private = "file")
Refuse :: struct {}
@(private = "file")
Rescue :: struct {}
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
}
// Something a booster throws at a cell. It is only for show.
@(private = "file")
Flight :: struct {
	from, to: Point,
	mesh:     Mesh_Id,
	size:     f32,
	spin:     f32, // turns on the way
	arc:      f32, // how high it swings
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
	update_particles(&bits, dt)
	update_particles(&sparks, dt)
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
	if step == .Transform do falls = 0
	order, fall := 0, -1
	carry := Carry{} // whose hits the events that follow are
	swallowing: bool
	for e, n in events do #partial switch e.kind {
	case .Transformed:
		tile := transmute(rules.Tile)e.b
		// A repainted animal and a hatched egg change after what caused it, the rest before anything pops.
		late := tile.kind == .Animal || tile.kind == .Chick
		if step != (.Clear if late else .Transform) do continue
		wait := order * 2 if party_age > 0 else order
		start(0.2, Become{tile}, tile.id, wait = wait + 4 if late else wait)
		order += 1
	case .Cleared:
		if step != .Clear do continue
		if swallowing {
			if v := find(e.a); v != nil do start(0.3, Gather{v.at, carry.from}, e.a)
			continue
		}
		clear_tile(e, carried(&carry, spot(int(e.b)), int(e.c)))
	case .Thawed:
		if step == .Clear do start(0.14, Thaw{}, e.a, wait = int(e.c) + carried(&carry, spot(int(e.b)), int(e.c)))
	case .Black_Hole:
		if step != .Clear do continue
		swallowing = true
		carry = {from = spot(int(e.a))}
		start(0.35, Burst{carry.from, .None, 1.5}, wait = 0)
	case .Finale:
		if step != .Clear do continue
		// Three rings of it, one after another.
		for i in 0 ..< 3 {
			start(0.5, Burst{spot(int(e.a)), .Disco, 0}, wait = i * 4)
		}
	case .Blast:
		if step != .Clear do continue
		swallowing = false
		at := spot(int(e.b))
		kind := rules.Kind(e.a)
		carry = {kind = kind, from = at, last = at}
		#partial switch kind {
		case .Rocket_H:
			start(f32(state.width) * TICK, Streak{at = at, across = true}, wait = int(e.c))
		case .Rocket_V:
			start(f32(state.height) * TICK, Streak{at = at}, wait = int(e.c))
		case .Blowtorch:
			// Its flame runs along the row and the column it melts.
			start(f32(state.width) * TICK, Streak{at = at, across = true}, wait = int(e.c))
			start(f32(state.height) * TICK, Streak{at = at}, wait = int(e.c))
		case:
			start(0.4 if kind == .Disco else 0.25, Burst{at, kind, reach_of(n, at)}, wait = int(e.c))
		}
	case .Swapped:
		if step != .Clear do continue
		if v := find(e.a); v != nil do start(0.35, Slide{v.at, spot(int(e.b))}, e.a)
	case .Moves_Given:
		if step == .Clear do start(0.9, Popup{spot(int(e.a)), "*5"} /* reads +5, see font */, free = true)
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
		if (step == .Rescue && fall == falls) || (step == .Clear && fall < 0) do start(0.3, Rescue{}, e.a)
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
		if v := find(e.a); v != nil do start(0.45, Slide{v.at, spot(int(e.b))}, e.a, wait = 12)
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
			start(0.3, Appear{}, state.cells[i].id, wait = i / state.width)
		}
		middle := Point{f32(state.width - 1), f32(state.height - 1)} / 2
		start(0.5, Burst{middle, .Rewind, f32(max(state.width, state.height))})
	}
}

// What a booster throws, from where it went off.
@(private = "file")
Carry :: struct {
	kind:       rules.Kind,
	from, last: Point,
	tick:       int,
}

// Sends it to a cell that is hit at `tick`, and says how many ticks longer that cell has to wait.
@(private = "file")
carried :: proc(c: ^Carry, to: Point, tick: int) -> int {
	FLIGHT :: 8
	#partial switch c.kind {
	case .BeeSwarm:
		start(TICK * f32(tick + FLIGHT), Flight{from = c.from, to = to, mesh = shape.bees, size = 0.6, arc = 1.2})
		return FLIGHT
	case .Genie:
		start(TICK * f32(tick + FLIGHT), Flight{from = c.from, to = to, mesh = shape.sparkle, size = 0.8, spin = 6, arc = 1.5})
		return FLIGHT
	case .MeteorShower:
		start(TICK * FLIGHT, Flight{from = to + {-2, 6}, to = to, mesh = shape.meteor, size = 0.9}, wait = tick)
		return FLIGHT
	case .Boomerang:
		// One boomerang, from each cell it hits to the next.
		start(TICK * f32(max(1, tick - c.tick)), Flight{from = c.last, to = to, mesh = shape.boomerang, size = 0.9, spin = 6}, wait = c.tick)
		c.last, c.tick = to, tick
	case .RainCloud:
		return 6 // the drops have to land first
	}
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
	case .RainCloud:
		for column in 0 ..< state.width do for row in 0 ..< state.height {
			spray(&bits, f32(column), f32(row) + 0.8, WATER, 2, speed = 0.5, size = 0.1, life = 0.45, gravity = 14, long = 3, spread = 0.5)
		}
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
			p := w.from + (w.to - w.from) * k
			p.y += w.arc * math.sin(k * math.PI)
			put(.Free, w.mesh, scaled(turned(moved(board, p.x, p.y, 3), w.spin * k * math.PI), w.size, w.size, w.size))
		case Popup:
			at := moved(board, w.at.x, w.at.y + ease_out_back(min(1, k * 2)), 4)
			text(.Free, at, w.chars, 0.9 * (1 - k * k * k), 0xffe75e)
		}
	}
	put_particles(board)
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
