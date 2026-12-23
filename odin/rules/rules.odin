// The whole game, with no rendering or clock.
// `node odin/build.mjs test` compares it with recorded games, see check/check.odin.
//
// Same level + same seed + same moves = same board, always. So every random choice goes through
// random_int, and only integers are used, in loops that run in a fixed order.
//
// Procedures that change the board take a `log` of what happens, for the game to animate. It may be nil.
package rules

MAX_CELLS :: 128
MAX_GOALS :: 8

// Which cells of a board: fast to copy and to look up, for the bots.
Cells :: bit_set[0 ..< MAX_CELLS;u128]

Kind :: enum u8 {
	None,
	Animal,
	Rocket_H,
	Rocket_V,
	Bomb,
	Disco,
	Crate,
	Chick, // falls like an animal, but nothing clears it. It is rescued when it lands on the lowest cell of its column.
}

Tile :: bit_field u32 {
	kind:   Kind | 3,
	color:  u32  | 3,
	// An animal in ice: the first blast only thaws it. It falls like any other.
	frozen: bool | 1,
	id:     u32  | 25,
}

// What a goal counts: an animal's colour, or one of these.
CRATE_GOAL :: 8
ICE_GOAL :: 9
RESCUE_GOAL :: 10
Goal :: struct {
	target, left: u32,
}

Status :: enum u8 {
	Playing,
	Won,
	Lost,
}

Event_Kind :: enum u32 {
	Cleared, // id, index, tick
	Thawed, // id, index, tick
	Blast, // kind, index, tick
	Created, // index, tile
	Clear_Done,
	Transform_Begin,
	Transformed, // index, tile
	Fall_Begin,
	Moved, // id, index
	Spawned, // tile, index, from y
	Shuffle_Begin,
	Shuffled, // id, index
	Rescued, // id, index. Another Fall_Begin follows.
	Rocket_Given, // index, tile
}
Event :: struct {
	kind:    Event_Kind,
	a, b, c: u32,
}
Log :: [dynamic; 1024]Event

// Cells in the order they were found, and which ones those are.
Group :: struct {
	cells: [dynamic; MAX_CELLS]u8,
	has:   Cells,
}

Booster :: enum u8 {
	None,
	Rocket,
	Bomb,
	Disco,
}

State :: struct {
	rng, next_id:  u32,
	width, height: int,
	colors:        u32,
	moves_left:    u32,
	status:        Status,
	goals:         [dynamic; MAX_GOALS]Goal,
	holes:         Cells, // not part of the board
	cells:         [MAX_CELLS]Tile, // row by row from the bottom: index = y * width + x
}

is_booster :: proc(t: Tile) -> bool {
	return t.kind >= .Rocket_H && t.kind <= .Disco
}

booster_for :: proc(group_size: int) -> Booster {
	switch {
	case group_size >= 9:
		return .Disco
	case group_size >= 7:
		return .Bomb
	case group_size >= 5:
		return .Rocket
	}
	return .None
}

// Whether two touching tiles belong to the same group.
joins :: proc(a, b: Tile) -> bool {
	if is_booster(a) do return is_booster(b)
	return a.kind == .Animal && b.kind == .Animal && a.color == b.color
}

@(private)
emit :: proc(log: ^Log, kind: Event_Kind, a: u32 = 0, b := 0, c := 0) {
	if log != nil do append(log, Event{kind, a, u32(b), u32(c)})
}

@(private)
add :: proc(g: ^Group, i: int) {
	if i in g.has do return
	g.has += {i}
	append(&g.cells, u8(i))
}

// ---------- Setup ----------

create :: proc(level: ^Level, seed: u32) -> (s: State) {
	s.rng = seed
	s.next_id = 1
	s.width, s.height = level.width, level.height
	s.colors = level.colors
	s.moves_left = level.moves
	s.goals = level.goals
	s.holes = level.holes
	for i in 0 ..< count(&s) do if i in level.crates do s.cells[i] = new_tile(&s, .Crate, 0)
	for i in 0 ..< count(&s) do if i in level.chicks do s.cells[i] = new_tile(&s, .Chick, 0)
	for i in 0 ..< count(&s) {
		if s.cells[i].kind != .None || i in s.holes do continue
		s.cells[i] = new_tile(&s, .Animal, random_int(&s, s.colors))
		s.cells[i].frozen = i in level.frozen
	}
	shuffle_if_stuck(&s, nil)
	return
}

count :: proc(s: ^State) -> int {
	return s.width * s.height
}

// mulberry32: 32-bit integer maths, identical on every device.
@(private)
random_int :: proc(s: ^State, n: u32) -> u32 {
	s.rng += 0x6d2b79f5
	t := s.rng
	t = (t ~ (t >> 15)) * (t | 1)
	t ~= t + (t ~ (t >> 7)) * (t | 61)
	return (t ~ (t >> 14)) % n
}

@(private)
new_tile :: proc(s: ^State, kind: Kind, color: u32) -> Tile {
	defer s.next_id += 1
	return {kind = kind, color = color, id = s.next_id}
}

// ---------- Looking at the board ----------

@(private)
neighbors :: proc(s: ^State, i: int) -> (out: [dynamic; 4]int) {
	x := i % s.width
	if x > 0 do append(&out, i - 1)
	if x < s.width - 1 do append(&out, i + 1)
	if i >= s.width do append(&out, i - s.width)
	if i + s.width < count(s) do append(&out, i + s.width)
	return
}

// The touching animals of one kind, or the touching boosters, around a cell.
group_at :: proc(s: ^State, start: int) -> (out: Group) {
	if start < 0 || start >= count(s) do return
	first := s.cells[start]
	if first.kind == .None || first.kind == .Crate || first.kind == .Chick do return
	add(&out, start)
	for k := 0; k < len(out.cells); k += 1 {
		near := neighbors(s, int(out.cells[k]))
		for n in near do if joins(first, s.cells[n]) do add(&out, n)
	}
	return
}

can_tap :: proc(s: ^State, i: int) -> bool {
	if s.status != .Playing || i < 0 || i >= count(s) do return false
	if is_booster(s.cells[i]) do return true
	near := neighbors(s, i)
	for n in near do if joins(s.cells[i], s.cells[n]) do return true
	return false
}

@(private)
is_stuck :: proc(s: ^State) -> bool {
	for i in 0 ..< count(s) {
		tile := s.cells[i]
		if is_booster(tile) do return false
		if (i + 1) % s.width != 0 && joins(tile, s.cells[i + 1]) do return false
		if i + s.width < count(s) && joins(tile, s.cells[i + s.width]) do return false
	}
	return true
}

// Tells boards apart: the same for equal boards, and almost certainly different for others.
hash :: proc(s: ^State) -> (h: u32) {
	h = 0x811c9dc5
	for word in ([?]u32{s.rng, s.next_id, u32(s.width), u32(s.height), s.colors, s.moves_left, u32(s.status)}) do fold(&h, word)
	for g in s.goals {
		fold(&h, g.target)
		fold(&h, g.left)
	}
	HOLE :: 7
	for i in 0 ..< count(s) do fold(&h, HOLE if i in s.holes else transmute(u32)s.cells[i])
	return
}

// Adds a number to a hash (FNV-1a).
fold :: proc(h: ^u32, word: u32) {
	h^ = (h^ ~ word) * 0x01000193
}

// ---------- Playing a move ----------

// Plays a tap on a cell. Returns false if the tap does nothing.
play :: proc(s: ^State, index: int, log: ^Log) -> bool {
	if !can_tap(s, index) do return false
	blast(s, index, log)
	settle(s, log)
	return true
}

// The first half of a move: everything that clears. All goal progress happens here, except rescues.
// Only for a cell that can be tapped.
blast :: proc(s: ^State, index: int, log: ^Log) {
	s.moves_left -= 1
	if is_booster(s.cells[index]) do fire(s, index, log)
	else do clear_group(s, index, log)
	emit(log, .Clear_Done)
}

@(private)
settle :: proc(s: ^State, log: ^Log) {
	fall(s, log)
	for rescue(s, log) do fall(s, log)
	left: u32
	for g in s.goals do left += g.left
	if left == 0 do s.status = .Won
	else if s.moves_left == 0 do s.status = .Lost
	else do shuffle_if_stuck(s, log)
}

@(private)
count_goal :: proc(s: ^State, target: u32) {
	for &g in s.goals do if g.target == target {
		if g.left > 0 do g.left -= 1
		return
	}
}

// Breaks the ice around an animal and counts it towards the goals.
@(private)
thaw :: proc(s: ^State, i: int, tick: int, log: ^Log) {
	s.cells[i].frozen = false
	count_goal(s, ICE_GOAL)
	emit(log, .Thawed, s.cells[i].id, i, tick)
}

// Empties a cell and counts it towards the goals.
@(private)
remove :: proc(s: ^State, i: int) -> Tile {
	tile := s.cells[i]
	s.cells[i] = {}
	if tile.kind == .Crate do count_goal(s, CRATE_GOAL)
	if tile.kind == .Animal do count_goal(s, tile.color)
	if tile.kind == .Chick do count_goal(s, RESCUE_GOAL)
	return tile
}

@(private)
random_rocket :: proc(s: ^State) -> Kind {
	return .Rocket_H if random_int(s, 2) != 0 else .Rocket_V
}

@(private)
clear_group :: proc(s: ^State, index: int, log: ^Log) {
	color := s.cells[index].color
	group := group_at(s, index)
	crates: Group
	for cell in group.cells {
		i := int(cell)
		near := neighbors(s, i)
		for n in near do if s.cells[n].kind == .Crate do add(&crates, n)
	}

	// Frozen animals only thaw, and don't count towards a booster.
	cleared := 0
	at := 0 // the tapped cell, or the nearest one that wasn't frozen
	for cell in group.cells {
		i := int(cell)
		if s.cells[i].frozen {
			thaw(s, i, 0, log)
			continue
		}
		if cleared == 0 do at = i
		cleared += 1
		emit(log, .Cleared, remove(s, i).id, i, 0)
	}
	for i in crates.cells do emit(log, .Cleared, remove(s, int(i)).id, int(i), 1)

	kind: Kind
	switch booster_for(cleared) {
	case .None:
		return
	case .Rocket:
		kind = random_rocket(s)
	case .Bomb:
		kind = .Bomb
	case .Disco:
		kind = .Disco
	}
	s.cells[at] = new_tile(s, kind, color)
	emit(log, .Created, u32(at), int(transmute(u32)s.cells[at]))
}

// Drops everything into the gaps and refills each column from its own top.
// Crates stay put and shelter what is below. Tiles pass behind holes.
@(private)
fall :: proc(s: ^State, log: ^Log) {
	emit(log, .Fall_Begin)
	for x in 0 ..< s.width {
		column: [dynamic; MAX_CELLS]u8 // the cells of this column that exist, from the bottom
		for y in 0 ..< s.height {
			i := y * s.width + x
			if i not_in s.holes do append(&column, u8(i))
		}
		if len(column) == 0 do continue

		free := 0
		for index, k in column {
			tile := s.cells[index]
			if tile.kind == .None do continue
			if tile.kind == .Crate {
				free = k
			} else if free != k {
				s.cells[index] = {}
				s.cells[column[free]] = tile
				emit(log, .Moved, tile.id, int(column[free]))
			}
			free += 1
		}
		top := int(column[len(column) - 1]) / s.width
		for k in free ..< len(column) {
			tile := new_tile(s, .Animal, random_int(s, s.colors))
			s.cells[column[k]] = tile
			emit(log, .Spawned, transmute(u32)tile, int(column[k]), top + k - free + 1)
		}
	}
}

// Takes the chicks off the ground. Returns whether there were any, because then what is above them has to fall.
@(private)
rescue :: proc(s: ^State, log: ^Log) -> (any: bool) {
	if !has_chicks(s) do return
	for x in 0 ..< s.width {
		i := ground(s, x)
		if i < 0 || s.cells[i].kind != .Chick do continue
		emit(log, .Rescued, remove(s, i).id, i)
		any = true
	}
	return
}

// The lowest cell of a column, or -1 if it has none.
ground :: proc(s: ^State, x: int) -> int {
	for i := x; i < count(s); i += s.width do if i not_in s.holes do return i
	return -1
}

// Whether any chick is still waiting. Quick, because the bots ask it all the time.
has_chicks :: proc(s: ^State) -> bool {
	for g in s.goals do if g.target == RESCUE_GOAL do return g.left > 0
	return false
}

@(private)
shuffle_if_stuck :: proc(s: ^State, log: ^Log) {
	if !is_stuck(s) do return
	spots: [dynamic; MAX_CELLS]int
	for i in 0 ..< count(s) do if s.cells[i].kind == .Animal && !s.cells[i].frozen do append(&spots, i)
	for attempt := 0; attempt < 50 && is_stuck(s); attempt += 1 {
		for k := len(spots); k > 1; k -= 1 {
			a, b := spots[k - 1], spots[int(random_int(s, u32(k)))]
			s.cells[a], s.cells[b] = s.cells[b], s.cells[a]
		}
	}
	emit(log, .Shuffle_Begin)
	for i in spots do emit(log, .Shuffled, s.cells[i].id, i)
	if is_stuck(s) do give_rocket(s, log)
}

// The last resort, when no order of the animals gives a move: one of them becomes a rocket.
@(private)
give_rocket :: proc(s: ^State, log: ^Log) {
	free, any: [dynamic; MAX_CELLS]int
	for i in 0 ..< count(s) do if s.cells[i].kind == .Animal {
		append(&any, i)
		if !s.cells[i].frozen do append(&free, i)
	}
	if len(free) == 0 do free = any
	if len(free) == 0 do return // only crates and chicks
	i := free[random_int(s, u32(len(free)))]
	tile := &s.cells[i]
	if tile.frozen do count_goal(s, ICE_GOAL)
	tile.frozen = false
	tile.kind = random_rocket(s)
	emit(log, .Rocket_Given, u32(i), int(transmute(u32)tile^))
}

// ---------- Setting off boosters, and everything they set off in turn ----------

@(private)
Firing :: struct {
	s:      ^State,
	log:    ^Log,
	queue:  [dynamic; MAX_CELLS]struct {
		tile:        Tile,
		index, tick: int,
	},
	thawed: Cells,
}

// Ice takes the blast for its animal, and protects it for the rest of the move.
@(private)
shielded :: proc(f: ^Firing, i, tick: int) -> bool {
	if i in f.thawed do return true
	if !f.s.cells[i].frozen do return false
	f.thawed += {i}
	thaw(f.s, i, tick, f.log)
	return true
}

@(private)
hit :: proc(f: ^Firing, i, tick: int) {
	if f.s.cells[i].kind == .None || f.s.cells[i].kind == .Chick || shielded(f, i, tick) do return
	tile := remove(f.s, i)
	emit(f.log, .Cleared, tile.id, i, tick)
	if is_booster(tile) do append(&f.queue, type_of(f.queue[0]){tile, i, tick + 1})
}

@(private)
blast_row :: proc(f: ^Firing, x, y, tick: int) {
	emit(f.log, .Blast, u32(Kind.Rocket_H), y * f.s.width + x, tick)
	for k in 0 ..< f.s.width do hit(f, y * f.s.width + k, tick + abs(k - x))
}

@(private)
blast_column :: proc(f: ^Firing, x, y, tick: int) {
	emit(f.log, .Blast, u32(Kind.Rocket_V), y * f.s.width + x, tick)
	for k in 0 ..< f.s.height do hit(f, k * f.s.width + x, tick + abs(k - y))
}

@(private)
blast_square :: proc(f: ^Firing, x, y, radius, tick: int) {
	emit(f.log, .Blast, u32(Kind.Bomb), y * f.s.width + x, tick)
	for yy in max(0, y - radius) ..< min(f.s.height, y + radius + 1) {
		for xx in max(0, x - radius) ..< min(f.s.width, x + radius + 1) {
			hit(f, yy * f.s.width + xx, tick + max(abs(xx - x), abs(yy - y)))
		}
	}
}

@(private)
fire :: proc(s: ^State, index: int, log: ^Log) {
	f := Firing {
		s   = s,
		log = log,
	}
	group := group_at(s, index)
	if len(group.cells) == 1 do hit(&f, index, 0)
	else do merge(&f, index, &group)
	go_off(&f)
}

// Sets off the boosters in these cells one after the other, and drops what is above. Not a move, only a show for after a win.
celebrate :: proc(s: ^State, cells: []u8, log: ^Log) {
	f := Firing {
		s   = s,
		log = log,
	}
	for cell, k in cells do hit(&f, int(cell), 2 * k)
	go_off(&f)
	emit(log, .Clear_Done)
	fall(s, log)
}

@(private)
go_off :: proc(f: ^Firing) {
	s := f.s
	for k := 0; k < len(f.queue); k += 1 {
		b := f.queue[k]
		x, y := b.index % s.width, b.index / s.width
		#partial switch b.tile.kind {
		case .Rocket_H:
			blast_row(f, x, y, b.tick)
		case .Rocket_V:
			blast_column(f, x, y, b.tick)
		case .Bomb:
			blast_square(f, x, y, 1, b.tick)
		case .Disco:
			emit(f.log, .Blast, u32(Kind.Disco), b.index, b.tick)
			for i in 0 ..< count(s) {
				if s.cells[i].kind == .Animal && s.cells[i].color == b.tile.color do hit(f, i, b.tick + 1)
			}
		}
	}
}

// Touching boosters merge: the strongest two decide what happens.
@(private)
merge :: proc(f: ^Firing, index: int, group: ^Group) {
	s := f.s
	x, y := index % s.width, index / s.width
	discos, bombs: int
	disco_color: u32
	for cell in group.cells {
		i := int(cell)
		tile := remove(s, i)
		emit(f.log, .Cleared, tile.id, i, 0)
		if tile.kind == .Bomb do bombs += 1
		if tile.kind != .Disco do continue
		if discos == 0 do disco_color = tile.color
		discos += 1
	}

	switch {
	case discos >= 2:
		emit(f.log, .Blast, u32(Kind.Disco), index, 1)
		for i in 0 ..< count(s) {
			tick := 1 + max(abs(i % s.width - x), abs(i / s.width - y))
			if s.cells[i].kind == .None || s.cells[i].kind == .Chick || shielded(f, i, tick) do continue
			emit(f.log, .Cleared, remove(s, i).id, i, tick)
		}
	case discos == 1:
		// Every animal of the disco's colour turns into the other booster, then they all go off.
		targets: Group
		for i in 0 ..< count(s) {
			if s.cells[i].kind == .Animal && s.cells[i].color == disco_color && !shielded(f, i, 1) do add(&targets, i)
		}
		emit(f.log, .Transform_Begin)
		for cell in targets.cells {
			i := int(cell)
			tile := remove(s, i) // counts towards the goal
			tile.kind = .Bomb if bombs > 0 else random_rocket(s)
			s.cells[i] = tile
			emit(f.log, .Transformed, u32(i), int(transmute(u32)tile))
		}
		emit(f.log, .Blast, u32(Kind.Disco), index, 0)
		for i, k in targets.cells do hit(f, int(i), k + 1)
	case bombs >= 2:
		blast_square(f, x, y, 2, 1)
	case bombs == 1:
		for d in -1 ..= 1 { 	// three rows and three columns, one at a time
			if y + d >= 0 && y + d < s.height do blast_row(f, x, y + d, 1)
			if x + d >= 0 && x + d < s.width do blast_column(f, x + d, y, 1)
		}
	case:
		blast_row(f, x, y, 1)
		blast_column(f, x, y, 1)
	}
}
