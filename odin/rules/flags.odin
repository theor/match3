// Feature flags for boosters that are not in the game yet.
//
// They are all off, and with all of them off the rules play exactly as recorded in
// check/games.txt. Turning one on changes what the rules do, so a board played with
// one set of flags is a different board from the same level and seed played with
// another. Keep one set for a whole process.
//
// How to turn them on:
//   rules.enable("storm")                  one, by the name below
//   rules.enable_all()                     all of them
//   The game reads ANIMAL_BLAST_FEATURES=storm,egg when it starts.
//   The balancer takes --feature storm, and --feature all.
//
// Where each one comes from:
//   blowtorch, dynamite                     a group of 5 that touches ice or crates
//                                           dynamite blasts 3x3 and breaks crates
//                                           one step further out
//   hourglass                               a group of 12 or more
//   gift, egg                               a gift box left beside a group of 7 or 8,
//                                           or a & in a level's drawing; an egg from a
//                                           four that touches no crates, or a + in one
//   storm, big_bang, finale, black_hole     what touching boosters merge into
//   boomerang, tornado, paintbrush,         what a gift box pops out
//   rain_cloud, bee_swarm, meteor_shower,
//   genie, parade, rewind
//
// Reach is measured in BALANCING.md: blowtorch, dynamite and hourglass win points
// back or add a resource the base set lacks; the pool and the merges differ from
// every base booster but only reach a board through a gift box, which a match of
// seven or eight now leaves beside itself and a level's drawing can also place.
package rules

Feature :: enum u8 {
	Blowtorch,
	Dynamite,
	Hourglass,
	Gift,
	Egg,
	Storm,
	BigBang,
	Finale,
	BlackHole,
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

N_FEATURES :: 18

// The names enable takes, in the order of Feature.
NAMES :: [N_FEATURES]string{
	"blowtorch",
	"dynamite",
	"hourglass",
	"gift",
	"egg",
	"storm",
	"big_bang",
	"finale",
	"black_hole",
	"boomerang",
	"tornado",
	"paintbrush",
	"rain_cloud",
	"bee_swarm",
	"meteor_shower",
	"genie",
	"parade",
	"rewind",
}

// The flags that are on right now.
active: bit_set[0 ..< N_FEATURES; u32]

on :: proc(f: Feature) -> bool {
	return int(f) in active
}

// Turns one on by name. Reports whether the name exists.
enable :: proc(name: string) -> bool {
	for n, i in NAMES do if n == name {
		active += {i}
		return true
	}
	return false
}

enable_all :: proc() {
	for i in 0 ..< N_FEATURES do active += {i}
}

no_flags :: proc() {
	active = {}
}
// The flags that are on, as a mask of one bit per flag. A hot reload carries the
// mask across, so a replayed board plays the same as it did before the swap.
flag_mask :: proc() -> u32 {
	mask: u32 = 0
	for i in 0 ..< N_FEATURES {
		if on(Feature(i)) do mask |= u32(1) << u32(i)
	}
	return mask
}

// Turns exactly the flags in the mask on, and no others.
set_flag_mask :: proc(mask: u32) {
	active = {}
	for i in 0 ..< N_FEATURES {
		if mask & (u32(1) << u32(i)) != 0 do active += {i}
	}
}
