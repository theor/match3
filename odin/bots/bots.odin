// Players for measuring levels.
//  - Greedy: takes the tap that clears the most goals right now. Fast, but never thinks ahead.
//  - Planner: tries out what each tap could lead to, and takes the one that wins soonest on average.
//  - Mcts: does that for whole series of taps, so it can set something up now and use it later.
//    The strongest, and its number of try-outs sets how strong.
// All see only what a person sees: none ever looks at which tiles will fall next.
package bots

import "../rules"
import "core:math"
import "core:slice"

Greedy :: struct {}
Planner :: struct {}
Mcts :: struct {
	try_outs: int, // spent on each move, up to MOST_TRY_OUTS
}
Bot :: union #no_nil {
	Greedy,
	Planner,
	Mcts,
}

// Chosen by measuring: four times as many tries only save 3 to 4% of the moves, and looking further ahead no more than that.

// How many moves each try-out goes on after the tap.
DEPTH :: 5
// Try-outs per tap in each round. After a round, the better half goes on to the next.
TRIES :: 4

MOST_TRY_OUTS :: 20_000

// The move to play. Not ok if there is none.
choose :: proc(bot: Bot, s: ^rules.State) -> (move: int, ok: bool) {
	switch b in bot {
	case Greedy:
		return greedy(s)
	case Planner:
		return plan(s)
	case Mcts:
		return search(s, b.try_outs)
	}
	return
}

// Plays until the level is won, and returns the number of moves it took. Not ok if it needed more than `limit`.
moves_to_win :: proc(bot: Bot, level: ^rules.Level, seed: u32, limit: u32) -> (moves: u32, ok: bool) {
	s := rules.create(level, seed)
	s.moves_left = limit
	for s.status == .Playing {
		move := choose(bot, &s) or_return
		rules.play(&s, move, nil)
	}
	return limit - s.moves_left, s.status == .Won
}

// The greedy choice among the cells outside `skip`.
@(private)
greedy :: proc(s: ^rules.State, skip := rules.Cells{}) -> (best: int, ok: bool) {
	before := remaining(s)
	best_score := -1
	scored := skip
	for i in 0 ..< rules.count(s) {
		if i in scored || !rules.can_tap(s, i) do continue
		group := rules.group_at(s, i)
		// Any cell of a group of animals does the same; for boosters the place matters.
		if s.cells[i].kind == .Animal do scored += group.has
		after := s^
		rules.blast(&after, i, nil)
		score := (before - remaining(&after)) * 3 + len(group.cells)
		if score > best_score do best, best_score, ok = i, score, true
	}
	return
}

// How much a tile under a chick counts, compared with one animal of a goal.
@(private)
UNDER_CHICK :: 2

// What is left of the goals. Crates and ice count more, because they are harder to reach.
@(private)
remaining :: proc(s: ^rules.State) -> (sum: int) {
	for g in s.goals do sum += int(g.left) * (3 if g.target >= rules.CRATE_GOAL else 1)
	if !rules.has_chicks(s) do return
	// What still lies under a chick has to go too, down to the ground.
	for x in 0 ..< s.width {
		below := 0
		for i := x; i < rules.count(s); i += s.width do #partial switch s.cells[i].kind {
		case .None:
		case .Chick:
			sum += below * UNDER_CHICK
		case:
			below += 1
		}
	}
	return
}

// The cells that do the same as a tap on `i`, itself included.
@(private)
same_tap :: proc(s: ^rules.State, i: int) -> rules.Cells {
	if s.cells[i].kind != .Animal do return {i}
	group := rules.group_at(s, i)
	// Where a booster lands depends on the tap, so then every cell of the group is a choice of its own.
	return group.has if rules.booster_for(len(group.cells)) == .None else {i}
}

// ---------- Planner ----------

@(private)
Option :: struct {
	move, cost: int,
}

@(private)
plan :: proc(s: ^rules.State) -> (move: int, ok: bool) {
	found: [dynamic; rules.MAX_CELLS]Option
	listed: rules.Cells
	for i in 0 ..< rules.count(s) {
		if i in listed || !rules.can_tap(s, i) do continue
		listed += same_tap(s, i)
		append(&found, Option{move = i})
	}
	if len(found) == 0 do return

	options := found[:]
	attempt: u32
	for len(options) > 1 {
		for _ in 0 ..< TRIES {
			// Every tap gets the same luck, so that only the taps differ.
			for &option in options {
				board := imagine(s, attempt, DEPTH + 1)
				option.cost += play_on(&board, option.move, true, 0)
			}
			attempt += 1
		}
		slice.sort_by(options, proc(a, b: Option) -> bool {
			return a.move < b.move if a.cost == b.cost else a.cost < b.cost
		})
		options = options[:(len(options) + 1) / 2]
	}
	return options[0].move, true
}

// A copy of the board to try things on, with luck that is never the real luck of this game.
@(private)
imagine :: proc(s: ^rules.State, attempt: u32, moves: u32) -> rules.State {
	board := s^
	board.rng = mix(s.rng, attempt)
	board.moves_left = moves // even when fewer are left
	return board
}

// Plays `first`, if there is one, and then greedily on, until the moves run out.
// Returns about how many moves the win took or would take, in hundredths, counting the `played` moves before.
@(private)
play_on :: proc(board: ^rules.State, first: int, has_first: bool, played: int) -> int {
	used := played
	tap, ok := first, has_first
	for ok {
		rules.play(board, tap, nil)
		used += 1
		if board.status != .Playing do break
		tap, ok = greedy(board)
	}
	return used * 100 if board.status == .Won else used * 100 + 100 + remaining(board) * 25
}

// ---------- Monte Carlo tree search ----------

// A sequence of taps from the real board. It is not one board: every try-out has other luck,
// so the same taps lead somewhere else each time, and the costs average over that.
@(private)
Node :: struct {
	cost:                 int,
	move:                 int,
	visits:               u32,
	offered:              u32, // how many times this tap was possible when its parent was visited
	first_child, sibling: u32,
}

// Chosen by measuring the moves needed on levels 4, 6, 11, 14 and 17.

// How many moves ahead every try-out goes, counting the taps in the tree.
HORIZON :: 6
// How much to look into taps that seem worse so far, in moves.
EXPLORE :: 1.5
// A node that was visited n times has room for WIDEN * n ^ WIDEN_POWER taps below it.
WIDEN :: 3.0
WIDEN_POWER :: 0.4

// Node 0 is the real board. One tree per thread, so that games can be played side by side.
@(private, thread_local)
nodes: [MOST_TRY_OUTS + 1]Node

@(private)
search :: proc(s: ^rules.State, try_outs: int) -> (move: int, ok: bool) {
	nodes[0] = {}
	used_nodes: u32 = 1
	for _ in 0 ..< min(try_outs, MOST_TRY_OUTS) {
		path: [dynamic; HORIZON + 1]u32
		append(&path, 0)
		board := s^
		next: int
		has_next := false
		for {
			node, new := descend(&board, path[len(path) - 1], &used_nodes) or_break
			// The first taps all get the same series of luck, so that only the taps differ.
			if len(path) == 1 do board = imagine(s, nodes[node].visits, HORIZON)
			append(&path, node)
			if new || len(path) > HORIZON {
				next, has_next = nodes[node].move, true
				break
			}
			rules.play(&board, nodes[node].move, nil)
			if board.status != .Playing do break
		}
		if len(path) == 1 do return // nothing can be tapped
		cost := play_on(&board, next, has_next, len(path) - (2 if has_next else 1))
		for n in path {
			nodes[n].visits += 1
			nodes[n].cost += cost
		}
	}

	best: u32
	for child := nodes[0].first_child; child != 0; child = nodes[child].sibling {
		a, b := &nodes[child], &nodes[best]
		if best == 0 || a.visits > b.visits || (a.visits == b.visits && a.cost < b.cost) do best = child
	}
	return nodes[best].move, best != 0
}

// Chooses the next tap below a node: a new one while there is room for it, or else the most promising one so far.
@(private)
descend :: proc(board: ^rules.State, at: u32, used_nodes: ^u32) -> (node: u32, new: bool, ok: bool) {
	covered: rules.Cells
	known := 0
	best_value := math.INF_F64
	for child := nodes[at].first_child; child != 0; child = nodes[child].sibling {
		n := &nodes[child]
		if !rules.can_tap(board, n.move) do continue
		covered += same_tap(board, n.move)
		known += 1
		n.offered += 1
		visits := f64(n.visits)
		value := f64(n.cost) / visits - 100 * EXPLORE * math.sqrt(math.ln(f64(n.offered)) / visits)
		if value < best_value do node, best_value = child, value
	}
	// Boards offer dozens of taps. Trying them all equally would waste the budget, so new ones are let in gradually.
	room := WIDEN * math.pow(f64(nodes[at].visits + 1), WIDEN_POWER)
	if f64(known) < room && int(used_nodes^) < len(nodes) {
		if move, found := greedy(board, covered); found {
			node = used_nodes^
			used_nodes^ += 1
			nodes[node] = {
				move    = move,
				offered = 1,
				sibling = nodes[at].first_child,
			}
			nodes[at].first_child = node
			return node, true, true
		}
	}
	return node, false, node != 0
}

@(private)
mix :: proc(a, b: u32) -> u32 {
	x := a * 0x9e3779b1 + (b + 1) * 0x85ebca6b
	x = (x ~ (x >> 15)) * 0x2c1b3c6d
	x = (x ~ (x >> 12)) * 0x297a2d39
	return x ~ (x >> 15)
}
