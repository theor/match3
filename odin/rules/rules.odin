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

	// Boosters behind feature flags, see flags.odin. Their values stay the same
	// whatever the flags say, and none of them appears while its flag is off.
	Blowtorch,
	Dynamite,
	Hourglass,
	Gift,
	Egg, // falls like an animal. A group clearing beside it hatches it into a chick.
	Boomerang,
	Tornado,
	Paintbrush,
	RainCloud,
	BeeSwarm,
	MeteorShower,
	Genie,
	Parade,
	Rewind,
}

Tile :: bit_field u32 {
	kind:   Kind | 5,
	color:  u32  | 3,
	// An animal in ice: the first blast only thaws it. It falls like any other.
	frozen: bool | 1,
	id:     u32  | 23,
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
	Moves_Given, // index, amount. The hourglass gives moves back.
	Swapped, // id, index. The tornado puts a tile somewhere else at once.
	Rewound, // index. The rewind put the whole board back; show the board the rules hold.
	Black_Hole, // index. What is cleared up to the next blast was swallowed into it.
	Finale, // index. Three discos: the next blast takes the whole board.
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

// What a move started from, so the rewind booster can put the board back.
Rewind :: struct {
	valid:      bool,
	cells:      [MAX_CELLS]Tile,
	goals:      [MAX_GOALS]Goal,
	goal_count: u32,
	moves_left: u32,
	rng, next_id: u32,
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
	rewind:        Rewind, // filled before every move, for the rewind booster
}

// The four boosters that merge when they touch.
merging :: proc(t: Tile) -> bool {
	return t.kind >= .Rocket_H && t.kind <= .Disco
}

// Tappable: the four above, and the new ones whose flag is on.
is_booster :: proc(t: Tile) -> bool {
	if merging(t) do return true
	return kind_is_booster(t.kind)
}

// Whether a kind is one of the new boosters, and its flag is on.
kind_is_booster :: proc(kind: Kind) -> bool {
	#partial switch kind {
	case .Blowtorch:
		return on(.Blowtorch)
	case .Dynamite:
		return on(.Dynamite)
	case .Hourglass:
		return on(.Hourglass)
	case .Gift:
		return on(.Gift)
	case .Boomerang:
		return on(.Boomerang)
	case .Tornado:
		return on(.Tornado)
	case .Paintbrush:
		return on(.Paintbrush)
	case .RainCloud:
		return on(.RainCloud)
	case .BeeSwarm:
		return on(.BeeSwarm)
	case .MeteorShower:
		return on(.MeteorShower)
	case .Genie:
		return on(.Genie)
	case .Parade:
		return on(.Parade)
	case .Rewind:
		return on(.Rewind)
	case:
		return false // The egg is not a booster: only a group clearing beside it hatches it.
	}
}

// Whether a group of cells holds any of these, for levels that place new tiles.
@(private)
any_of :: proc(set: Cells) -> bool {
	for i in 0 ..< MAX_CELLS do if i in set do return true
	return false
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

// Whether two touching tiles belong to the same group. Only the four merge when
// they touch; the new boosters are tapped on their own.
joins :: proc(a, b: Tile) -> bool {
	if merging(a) do return merging(b)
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
	assert(on(.Gift) || !any_of(level.gifts), "a level places gift boxes, so the gift feature has to be on")
	assert(on(.Egg) || !any_of(level.eggs), "a level places eggs, so the egg feature has to be on")
	for i in 0 ..< count(&s) do if i in level.gifts do s.cells[i] = new_tile(&s, .Gift, 0)
	for i in 0 ..< count(&s) do if i in level.eggs do s.cells[i] = new_tile(&s, .Egg, 0)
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
	// The rewind booster needs the board as it was before this move. A rewind tap
	// is not saved itself, so it undoes the move before it.
	if on(.Rewind) && s.cells[index].kind != .Rewind do snapshot(s)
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

// What tapping this group of animals would leave behind, or .None. A rocket is
// .Rocket_H here; the move picks its direction.
group_leaves :: proc(s: ^State, group: ^Group) -> Kind {
	cleared := 0 // frozen animals only thaw
	touches_ice, touches_crates: bool
	for cell in group.cells {
		i := int(cell)
		if s.cells[i].frozen do touches_ice = true
		else do cleared += 1
		for n in neighbors(s, i) {
			if s.cells[n].frozen do touches_ice = true
			if s.cells[n].kind == .Crate do touches_crates = true
		}
	}
	if on(.Hourglass) && cleared >= 12 do return .Hourglass
	switch booster_for(cleared) {
	case .None:
		// An egg from a four of its own, in a column the crates do not reach:
		// a chick clogs a column it cannot leave, so not from a crate floor.
		if cleared == 4 && on(.Egg) && !touches_crates do return .Egg
	case .Rocket:
		if on(.Blowtorch) && touches_ice do return .Blowtorch
		if on(.Dynamite) && touches_crates do return .Dynamite
		return .Rocket_H
	case .Bomb:
		return .Bomb
	case .Disco:
		return .Disco
	}
	return .None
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

	// Asked before anything thaws or breaks.
	leaves := group_leaves(s, &group)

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

	// An egg beside a cleared group hatches into a chick.
	if on(.Egg) {
		hatched: bool
		for cell in group.cells {
			for n in neighbors(s, int(cell)) {
				if s.cells[n].kind != .Egg do continue
				if !hatched {
					emit(log, .Transform_Begin)
					hatched = true
				}
				tile := &s.cells[n]
				tile.kind = .Chick
				emit(log, .Transformed, u32(n), int(transmute(u32)tile^))
			}
		}
	}

	// A group that could make a rocket picks its direction, even when a blowtorch
	// or dynamite takes its place, so the random numbers stay as recorded.
	rocket: Kind
	if booster_for(cleared) == .Rocket do rocket = random_rocket(s)
	kind := leaves
	if kind == .Rocket_H do kind = rocket
	if kind == .None do return
	s.cells[at] = new_tile(s, kind, color)
	emit(log, .Created, u32(at), int(transmute(u32)s.cells[at]))
	// A bomb of seven or eight also leaves a gift box beside it, the way the rest
	// of the boosters reach a board. A gift in place of the bomb would trade a
	// sure 3x3 for a chance, and the bots measured that as a loss.
	if kind == .Bomb && on(.Gift) do gift_beside(s, at, log)
}

// The gift box next to `at`: the first free animal neighbour, looking up first.
// The animal becomes the box in place, keeping its id, the way the gift's own
// pop does, so the board can turn its view over instead of leaving it behind.
@(private)
gift_beside :: proc(s: ^State, at: int, log: ^Log) {
	offs: [4]int = {-s.width, -1, 1, s.width}
	for off in offs {
		n := at + off
		if n < 0 || n >= count(s) do continue
		if n not_in s.holes && s.cells[n].kind == .Animal {
			s.cells[n].kind = .Gift
			s.cells[n].frozen = false
			emit(log, .Transformed, u32(n), int(transmute(u32)s.cells[n]))
			return
		}
	}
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
blast_square :: proc(f: ^Firing, x, y, radius, tick: int, kind: Kind = .Bomb) {
	emit(f.log, .Blast, u32(kind), y * f.s.width + x, tick)
	for yy in max(0, y - radius) ..< min(f.s.height, y + radius + 1) {
		for xx in max(0, x - radius) ..< min(f.s.width, x + radius + 1) {
			hit(f, yy * f.s.width + xx, tick + max(abs(xx - x), abs(yy - y)))
		}
	}
}

@(private)
fire :: proc(s: ^State, index: int, log: ^Log) {
	kind := s.cells[index].kind
	if on(.Hourglass) && kind == .Hourglass {
		// Five moves back, and nothing cleared.
		emit(log, .Cleared, s.cells[index].id, index, 0)
		remove(s, index)
		s.moves_left += 5
		emit(log, .Moves_Given, u32(index), 5, 0)
		return
	}
	if on(.Gift) && kind == .Gift {
		// Pops out a booster from the gift pool, and keeps its place and its id.
		pool, n := gift_pool()
		popped := pool[random_int(s, u32(n))]
		tile := &s.cells[index]
		tile.kind = popped
		if popped == .Paintbrush do tile.color = random_int(s, s.colors)
		emit(log, .Transformed, u32(index), int(transmute(u32)tile^))
		return
	}
	if on(.Rewind) && kind == .Rewind {
		if s.rewind.valid {
			emit(log, .Rewound, u32(index), 0, 0)
			restore(s)
		} else {
			emit(log, .Cleared, s.cells[index].id, index, 0) // nothing to undo yet: the tile is spent anyway
			remove(s, index)
		}
		return
	}
	f := Firing {
		s   = s,
		log = log,
	}
	group := group_at(s, index)
	if len(group.cells) == 1 do hit(&f, index, 0)
	else do merge(&f, index, &group)
	go_off(&f)
}

// One row of the gift pool: a feature flag and the kind it turns on.
@(private)
Gift_Row :: struct {
	feature: Feature,
	kind:    Kind,
}

// What a gift box can pop out: the boosters that no group makes.
@(private)
GIFT_POOL :: [9]Gift_Row{
	{.Boomerang, .Boomerang}, {.Tornado, .Tornado}, {.Paintbrush, .Paintbrush},
	{.RainCloud, .RainCloud}, {.BeeSwarm, .BeeSwarm}, {.MeteorShower, .MeteorShower},
	{.Genie, .Genie}, {.Parade, .Parade}, {.Rewind, .Rewind},
}

@(private)
gift_pool :: proc() -> (kinds: [9]Kind, n: int) {
	for row in GIFT_POOL do if on(row.feature) {
		kinds[n] = row.kind
		n += 1
	}
	if n == 0 {
		kinds[0] = .Rocket_H // a gift with no flags on still pops something
		n = 1
	}
	return
}

// ---------- The rewind booster ----------

// Remembers the board as it is now.
@(private)
snapshot :: proc(s: ^State) {
	s.rewind.valid = true
	s.rewind.cells = s.cells
	s.rewind.goal_count = u32(len(s.goals))
	for i in 0 ..< len(s.goals) do s.rewind.goals[i] = s.goals[i]
	s.rewind.moves_left = s.moves_left
	s.rewind.rng = s.rng
	s.rewind.next_id = s.next_id
}

// Puts the board back the way the last snapshot found it. The move that taps
// rewind still costs its move, and the snapshot is spent.
@(private)
restore :: proc(s: ^State) {
	snap := s.rewind // a copy, because the board below is written over the snapshot
	s.cells = snap.cells
	for i in 0 ..< int(snap.goal_count) do s.goals[i] = snap.goals[i]
	s.moves_left = snap.moves_left - 1
	s.rng = snap.rng
	s.next_id = snap.next_id
	s.rewind.valid = false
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
		case .Blowtorch:
			blowtorch(f, x, y, b.tick)
		case .Dynamite:
			blast_square(f, x, y, 1, b.tick, .Dynamite)
			// The shockwave breaks crates one step further out than the blast.
			for yy in max(0, y - 2) ..< min(f.s.height, y + 3) {
				for xx in max(0, x - 2) ..< min(f.s.width, x + 3) {
					if max(abs(xx - x), abs(yy - y)) == 2 && f.s.cells[yy*f.s.width + xx].kind == .Crate {
						hit(f, yy*f.s.width + xx, b.tick + 2)
					}
				}
			}
		case .Boomerang:
			boomerang(f, b.index, b.tick)
		case .Tornado:
			tornado(f, b.index, b.tick)
		case .Paintbrush:
			paint(f, b.index, b.tile.color, b.tick)
		case .RainCloud:
			rain(f, b.index, b.tick)
		case .BeeSwarm:
			bees(f, b.index, b.tick)
		case .MeteorShower:
			meteors(f, b.index, b.tick)
		case .Genie:
			genie(f, b.index, b.tick)
		case .Parade:
			parade(f, b.index, b.tile.color, b.tick)
		}
	}
}

// ---------- The boosters behind feature flags, see flags.odin ----------

// Heat melts the ice in a circle around the torch, and clears nothing else.
// The circle is the 5x5 around it without its corners.
@(private)
blowtorch :: proc(f: ^Firing, x, y, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.Blowtorch), y * s.width + x, tick)
	for yy in max(0, y - 2) ..< min(s.height, y + 3) {
		for xx in max(0, x - 2) ..< min(s.width, x + 3) {
			dx, dy := abs(xx - x), abs(yy - y)
			if dx + dy < 4 do melt(s, yy * s.width + xx, tick + dx + dy, f.log)
		}
	}
}

// Flies the rim of the board, clockwise from the top left, skipping holes.
@(private)
boomerang :: proc(f: ^Firing, index, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.Boomerang), index, tick)
	w, h, k := s.width, s.height, tick
	for xx in 0 ..< w {
		if i := (h - 1) * w + xx; i not_in s.holes { hit(f, i, k); k += 1 }
	}
	for yy := h - 2; yy >= 0; yy -= 1 {
		if i := yy * w + w - 1; i not_in s.holes { hit(f, i, k); k += 1 }
	}
	for xx := w - 2; xx >= 0; xx -= 1 {
		if i := xx; i not_in s.holes { hit(f, i, k); k += 1 }
	}
	for yy := 1; yy < h - 1; yy += 1 {
		if i := yy * w; i not_in s.holes { hit(f, i, k); k += 1 }
	}
}

// Swaps the tapped column with the column nearest a side, or with the other
// side when the tap is already on one. Rows where either cell is empty are
// left alone: the tap itself left a gap, and the fall fills it.
@(private)
tornado :: proc(f: ^Firing, index, tick: int) {
	s := f.s
	x := index % s.width
	emit(f.log, .Blast, u32(Kind.Tornado), index, tick)
	side := 0 if 2 * x <= s.width - 1 else s.width - 1
	if side == x do side = s.width - 1 - x
	for y in 0 ..< s.height {
		a, b := y * s.width + x, y * s.width + side
		if a in s.holes || b in s.holes do continue
		if s.cells[a].kind == .None || s.cells[b].kind == .None do continue
		s.cells[a], s.cells[b] = s.cells[b], s.cells[a]
		emit(f.log, .Swapped, s.cells[a].id, a)
		emit(f.log, .Swapped, s.cells[b].id, b)
	}
}

// Every animal of the brush's colour turns into the next colour.
@(private)
paint :: proc(f: ^Firing, index: int, color: u32, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.Paintbrush), index, tick)
	target := (color + 1) % s.colors
	emit(f.log, .Transform_Begin)
	for i in 0 ..< count(s) {
		if s.cells[i].kind == .Animal && s.cells[i].color == color {
			s.cells[i].color = target
			emit(f.log, .Transformed, u32(i), int(transmute(u32)s.cells[i]))
		}
	}
}

// Melts every speck of ice on the board.
@(private)
rain :: proc(f: ^Firing, index, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.RainCloud), index, tick)
	for i in 0 ..< count(s) do melt(s, i, tick + 1, f.log)
}

// Stings every third animal of the colour seen most, in board order.
@(private)
bees :: proc(f: ^Firing, index, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.BeeSwarm), index, tick)
	seen: [8]u32
	for i in 0 ..< count(s) {
		if s.cells[i].kind == .Animal do seen[s.cells[i].color] += 1
	}
	best: u32
	for c in u32(1) ..< s.colors do if seen[c] > seen[best] do best = c
	marked: u32
	for i in 0 ..< count(s) {
		if s.cells[i].kind != .Animal || s.cells[i].color != best do continue
		if marked % 3 == 2 do hit(f, i, tick + 1)
		marked += 1
	}
}

// Five single-cell blasts at random cells of the board.
@(private)
meteors :: proc(f: ^Firing, index, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.MeteorShower), index, tick)
	spot: [MAX_CELLS]int
	n: int
	for i in 0 ..< count(s) {
		if i not_in s.holes {
			spot[n] = i
			n += 1
		}
	}
	for k in 0 ..< 5 do hit(f, spot[random_int(s, u32(n))], tick + 2 + 2 * k)
}

// Grants the biggest wish the board asks for: ice melted, crates broken, or a
// chick carried straight home. Ties go to ice, then crates, then chicks.
@(private)
genie :: proc(f: ^Firing, index, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.Genie), index, tick)
	ice, crates, chicks: u32
	for i in 0 ..< count(s) {
		if s.cells[i].frozen do ice += 1
		if s.cells[i].kind == .Crate do crates += 1
		if s.cells[i].kind == .Chick do chicks += 1
	}
	if ice > 0 && ice >= crates && ice >= chicks {
		for i in 0 ..< count(s) do melt(s, i, tick + 1, f.log)
	} else if crates > 0 && crates >= chicks {
		for i in 0 ..< count(s) do if s.cells[i].kind == .Crate do hit(f, i, tick + 1)
	} else if chicks > 0 {
		for i in 0 ..< count(s) {
			if s.cells[i].kind == .Chick {
				tile := remove(s, i)
				emit(f.log, .Rescued, tile.id, i)
				emit(f.log, .Cleared, tile.id, i, tick + 1)
				break
			}
		}
	}
}

// Every animal of the tapped colour marches off the board, in board order.
@(private)
parade :: proc(f: ^Firing, index: int, color: u32, tick: int) {
	s := f.s
	emit(f.log, .Blast, u32(Kind.Parade), index, tick)
	step: u32
	for i in 0 ..< count(s) {
		if s.cells[i].kind == .Animal && s.cells[i].color == color {
			hit(f, i, tick + 1 + int(step))
			step += 1
		}
	}
}

// Swallows the eight neighbours, and blows wider for what it ate: one more
// ring for every three tiles. Ice takes the blast and thaws instead.
@(private)
black_hole :: proc(f: ^Firing, x, y, tick: int) {
	s := f.s
	emit(f.log, .Black_Hole, u32(y * s.width + x))
	eaten: u32
	for dy in -1 ..= 1 {
		for dx in -1 ..= 1 {
			if dx == 0 && dy == 0 do continue
			xx, yy := x + dx, y + dy
			if xx < 0 || xx >= s.width || yy < 0 || yy >= s.height do continue
			i := yy * s.width + xx
			t := s.cells[i]
			if t.kind == .None || t.kind == .Chick do continue
			if t.frozen {
				thaw(s, i, tick, f.log)
				continue
			}
			emit(f.log, .Cleared, remove(s, i).id, i, tick)
			eaten += 1
		}
	}
	blast_square(f, x, y, 1 + int(eaten / 3), tick + 1)
}

@(private)
melt :: proc(s: ^State, i, tick: int, log: ^Log) {
	if s.cells[i].frozen do thaw(s, i, tick, log)
}

// Touching boosters merge: the strongest two decide what happens, and three of
// a kind, or four mixed, do something new when those flags are on.
@(private)
merge :: proc(f: ^Firing, index: int, group: ^Group) {
	s := f.s
	x, y := index % s.width, index / s.width
	discos, bombs, rockets, total: int
	disco_color: u32
	rocket_at: [MAX_CELLS]int
	for cell in group.cells {
		i := int(cell)
		tile := remove(s, i)
		emit(f.log, .Cleared, tile.id, i, 0)
		total += 1
		if tile.kind == .Bomb do bombs += 1
		if tile.kind == .Rocket_H || tile.kind == .Rocket_V {
			rocket_at[rockets] = i
			rockets += 1
		}
		if tile.kind != .Disco do continue
		if discos == 0 do disco_color = tile.color
		discos += 1
	}

	switch {
	case on(.Finale) && discos >= 3:
		// The whole board, and every ice and crate on it, counted on the way.
		emit(f.log, .Finale, u32(index))
		emit(f.log, .Blast, u32(Kind.Disco), index, 1)
		for i in 0 ..< count(s) {
			tick := 1 + max(abs(i % s.width - x), abs(i / s.width - y))
			if s.cells[i].kind == .None || s.cells[i].kind == .Chick do continue
			if s.cells[i].frozen do thaw(s, i, tick, f.log)
			emit(f.log, .Cleared, remove(s, i).id, i, tick)
		}
	case on(.BigBang) && bombs >= 3:
		blast_square(f, x, y, 3, 1)
	case on(.Storm) && rockets >= 3:
		// Every rocket of the cluster fires its own row and column.
		for k in 0 ..< rockets {
			i := rocket_at[k]
			blast_row(f, i % s.width, i / s.width, 1)
			blast_column(f, i % s.width, i / s.width, 1)
		}
	case on(.BlackHole) && total >= 4:
		black_hole(f, x, y, 1)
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
