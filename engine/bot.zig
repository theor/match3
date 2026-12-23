//! Players for measuring levels.
//!  - greedy: takes the tap that clears the most goals right now. Fast, but never thinks ahead.
//!  - planner: tries out what each tap could lead to, and takes the one that wins soonest on average.
//!  - mcts: does that for whole series of taps, so it can set something up now and use it later.
//!    The strongest, and its number of try-outs sets how strong.
//! All see only what a person sees: none ever looks at which tiles will fall next.

const std = @import("std");
const rules = @import("rules.zig");
const levels = @import("levels.zig");
const State = rules.State;

pub const Bot = union(enum) {
    greedy,
    planner,
    /// How many try-outs it spends on each move, up to MOST_TRY_OUTS.
    mcts: u32,
};

// Chosen by measuring: four times as many tries only save 3 to 4% of the moves, and looking further ahead no more than that.

/// How many moves each try-out goes on after the tap.
const DEPTH = 5;
/// Try-outs per tap in each round. After a round, the better half goes on to the next.
const TRIES = 4;

pub const MOST_TRY_OUTS = 20_000;

/// The move to play, or null if there is none.
pub fn choose(bot: Bot, s: *const State) ?usize {
    return switch (bot) {
        .greedy => greedy(s),
        .planner => plan(s),
        .mcts => |try_outs| search(s, try_outs),
    };
}

/// Plays until the level is won, and returns the number of moves it took, or null if it needed more than `limit`.
pub fn movesToWin(bot: Bot, level: *const levels.Level, seed: u32, limit: u16) ?u16 {
    var s: State = .init(level, seed);
    s.moves_left = limit;
    while (s.status == .playing) {
        const move = choose(bot, &s) orelse return null;
        _ = s.play(move, rules.silent);
    }
    return if (s.status == .won) limit - @as(u16, @intCast(s.moves_left)) else null;
}

fn greedy(s: *const State) ?usize {
    return greedyExcept(s, 0);
}

/// The greedy choice among the cells outside `skip`.
fn greedyExcept(s: *const State, skip: rules.Mask) ?usize {
    const before = remaining(s);
    var best: ?usize = null;
    var best_score: i64 = -1;
    var scored = skip;
    for (0..s.count()) |i| {
        if (scored & rules.bit(i) != 0 or !s.canTap(i)) continue;
        const group = s.groupAt(i);
        // Any cell of a group of animals does the same; for boosters the place matters.
        if (s.cells[i].kind == .animal) scored |= group.mask;
        var copy = s.*;
        copy.blast(i, rules.silent);
        const score = (before - remaining(&copy)) * 3 + @as(i64, @intCast(group.len));
        if (score > best_score) {
            best = i;
            best_score = score;
        }
    }
    return best;
}

/// What is left of the goals. Crates and ice count more, because they are harder to reach.
fn remaining(s: *const State) i64 {
    var sum: i64 = 0;
    for (s.goals[0..s.goal_count]) |g| sum += @as(i64, g.left) * @as(i64, if (g.target >= rules.CRATE_GOAL) 3 else 1);
    return sum;
}

/// The cells that do the same as a tap on `i`, itself included.
fn sameTap(s: *const State, i: usize) rules.Mask {
    if (s.cells[i].kind != .animal) return rules.bit(i);
    const group = s.groupAt(i);
    // Where a booster lands depends on the tap, so then every cell of the group is a choice of its own.
    return if (rules.boosterFor(group.len) == .none) group.mask else rules.bit(i);
}

// ---------- Planner ----------

const Option = struct {
    move: u8,
    cost: i64 = 0,

    fn cheaper(_: void, a: Option, b: Option) bool {
        return if (a.cost == b.cost) a.move < b.move else a.cost < b.cost;
    }
};

fn plan(s: *const State) ?usize {
    var buffer: [rules.MAX_CELLS]Option = undefined;
    var found: usize = 0;
    var listed: rules.Mask = 0;
    for (0..s.count()) |i| {
        if (listed & rules.bit(i) != 0 or !s.canTap(i)) continue;
        listed |= sameTap(s, i);
        buffer[found] = .{ .move = @intCast(i) };
        found += 1;
    }
    if (found == 0) return null;
    var options = buffer[0..found];

    var attempt: u32 = 0;
    while (options.len > 1) {
        for (0..TRIES) |_| {
            // Every tap gets the same luck, so that only the taps differ.
            for (options) |*option| {
                var copy = imagine(s, attempt, DEPTH + 1);
                option.cost += playOn(&copy, option.move, 0);
            }
            attempt += 1;
        }
        std.mem.sort(Option, options, {}, Option.cheaper);
        options = options[0 .. (options.len + 1) / 2];
    }
    return options[0].move;
}

/// A copy of the board to try things on, with luck that is never the real luck of this game.
fn imagine(s: *const State, attempt: u32, moves: u32) State {
    var copy = s.*;
    copy.rng = mix(s.rng, attempt);
    copy.moves_left = moves; // even when fewer are left
    return copy;
}

/// Plays `first` and then greedily on, until the moves run out.
/// Returns about how many moves the win took or would take, in hundredths, counting the `played` moves before.
fn playOn(copy: *State, first: ?usize, played: i64) i64 {
    var used = played;
    var next = first;
    while (next) |tap| {
        _ = copy.play(tap, rules.silent);
        used += 1;
        if (copy.status != .playing) break;
        next = greedy(copy);
    }
    return if (copy.status == .won) used * 100 else used * 100 + 100 + remaining(copy) * 25;
}

// ---------- Monte Carlo tree search ----------

/// A sequence of taps from the real board. It is not one board: every try-out has other luck,
/// so the same taps lead somewhere else each time, and the costs average over that.
const Node = struct {
    move: u8 = 0,
    visits: u32 = 0,
    /// How many times this tap was possible when its parent was visited.
    offered: u32 = 0,
    cost: i64 = 0,
    first_child: u32 = 0,
    sibling: u32 = 0,
};

// Chosen by measuring the moves needed on levels 4, 6, 11, 14 and 17.

/// How many moves ahead every try-out goes, counting the taps in the tree.
const HORIZON = 6;
/// How much to look into taps that seem worse so far, in moves.
const EXPLORE = 1.5;
/// A node that was visited n times has room for WIDEN * n ^ WIDEN_POWER taps below it.
const WIDEN = 3.0;
const WIDEN_POWER = 0.4;

threadlocal var nodes: [MOST_TRY_OUTS + 1]Node = undefined;

fn search(s: *const State, try_outs: u32) ?usize {
    nodes[0] = .{};
    var used_nodes: u32 = 1;
    for (0..@min(try_outs, MOST_TRY_OUTS)) |_| {
        var path: [HORIZON + 1]u32 = undefined; // starts at node 0, the real board
        path[0] = 0;
        var len: usize = 1;
        var copy = s.*;
        var next: ?usize = null;
        while (true) {
            const at = path[len - 1];
            const step = descend(&copy, at, &used_nodes) orelse break;
            // The first taps all get the same series of luck, so that only the taps differ.
            if (len == 1) copy = imagine(s, nodes[step.node].visits, HORIZON);
            path[len] = step.node;
            len += 1;
            if (step.new or len > HORIZON) {
                next = nodes[step.node].move;
                break;
            }
            _ = copy.play(nodes[step.node].move, rules.silent);
            if (copy.status != .playing) break;
        }
        if (len == 1) return null; // nothing can be tapped
        const played: i64 = @intCast(if (next != null) len - 2 else len - 1);
        const cost = playOn(&copy, next, played);
        for (path[0..len]) |n| {
            nodes[n].visits += 1;
            nodes[n].cost += cost;
        }
    }

    var best: u32 = 0;
    var child = nodes[0].first_child;
    while (child != 0) : (child = nodes[child].sibling) {
        if (best == 0 or nodes[child].visits > nodes[best].visits or
            (nodes[child].visits == nodes[best].visits and nodes[child].cost < nodes[best].cost)) best = child;
    }
    return if (best == 0) null else nodes[best].move;
}

/// Chooses the next tap below a node: a new one while there is room for it, or else the most promising one so far.
fn descend(copy: *const State, at: u32, used_nodes: *u32) ?struct { node: u32, new: bool } {
    var covered: rules.Mask = 0;
    var known: u32 = 0;
    var best: u32 = 0;
    var best_value: f64 = std.math.inf(f64);
    var child = nodes[at].first_child;
    while (child != 0) : (child = nodes[child].sibling) {
        const node = &nodes[child];
        if (!copy.canTap(node.move)) continue;
        covered |= sameTap(copy, node.move);
        known += 1;
        node.offered += 1;
        const visits: f64 = @floatFromInt(node.visits);
        const mean = @as(f64, @floatFromInt(node.cost)) / visits;
        const value = mean - 100 * EXPLORE * @sqrt(@log(@as(f64, @floatFromInt(node.offered))) / visits);
        if (value < best_value) {
            best = child;
            best_value = value;
        }
    }
    // Boards offer dozens of taps. Trying them all equally would waste the budget, so new ones are let in gradually.
    const room = WIDEN * std.math.pow(f64, @floatFromInt(nodes[at].visits + 1), WIDEN_POWER);
    if (@as(f64, @floatFromInt(known)) < room and used_nodes.* < nodes.len) {
        if (greedyExcept(copy, covered)) |move| {
            const new = used_nodes.*;
            used_nodes.* += 1;
            nodes[new] = .{ .move = @intCast(move), .offered = 1, .sibling = nodes[at].first_child };
            nodes[at].first_child = new;
            return .{ .node = new, .new = true };
        }
    }
    return if (best == 0) null else .{ .node = best, .new = false };
}

fn mix(a: u32, b: u32) u32 {
    var x = a *% 0x9e3779b1 +% (b +% 1) *% 0x85ebca6b;
    x = (x ^ (x >> 15)) *% 0x2c1b3c6d;
    x = (x ^ (x >> 12)) *% 0x297a2d39;
    return x ^ (x >> 15);
}

test "the planner beats the greedy bot" {
    const level = &levels.all[5];
    var wins: [2]usize = .{ 0, 0 };
    for (1..41) |seed| for ([_]Bot{ .greedy, .planner }, &wins) |bot, *won| {
        if (movesToWin(bot, level, @intCast(seed * 99991), level.moves) != null) won.* += 1;
    };
    try std.testing.expect(wins[1] > wins[0] + 10);
}

test "mcts plays the same way every time" {
    for (levels.all) |level| {
        const s: State = .init(&level, 7);
        const move = choose(.{ .mcts = 100 }, &s);
        try std.testing.expect(s.canTap(move.?));
        try std.testing.expectEqual(move, choose(.{ .mcts = 100 }, &s));
    }
}

test "mcts beats the greedy bot, and thinking longer helps" {
    const level = &levels.all[5];
    var moves: [3]usize = .{ 0, 0, 0 };
    for (1..41) |seed| for ([_]Bot{ .greedy, .{ .mcts = 20 }, .{ .mcts = 300 } }, &moves) |bot, *sum| {
        sum.* += movesToWin(bot, level, @intCast(seed * 99991), 90) orelse 90;
    };
    try std.testing.expect(moves[1] < moves[0]);
    try std.testing.expect(moves[2] < moves[1]);
}

test {
    _ = levels; // runs the tests of that file too
}

// A safety net against typing mistakes. How hard a level should be is decided with `npm run balance`.
test "no level is close to impossible" {
    const games = 60;
    for (levels.all) |level| {
        var wins: usize = 0;
        for (1..games + 1) |seed| {
            if (movesToWin(.planner, &level, @intCast(seed * 99991), level.moves) != null) wins += 1;
        }
        errdefer std.debug.print("{s}: the planner wins {d} of {d}\n", .{ level.name, wins, games });
        try std.testing.expect(wins > games / 5);
    }
}
