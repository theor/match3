//! Players for measuring levels.
//!  - greedy: takes the tap that clears the most goals right now. Fast, but never thinks ahead.
//!  - planner: tries out what each tap could lead to, and takes the one that wins soonest on average.
//! Both see only what a person sees: neither ever looks at which tiles will fall next.

const std = @import("std");
const rules = @import("rules.zig");
const levels = @import("levels.zig");
const State = rules.State;

pub const Bot = enum { greedy, planner };

// Chosen by measuring: four times as many tries only save 3 to 4% of the moves, and looking further ahead no more than that.

/// How many moves each try-out goes on after the tap.
const DEPTH = 5;
/// Try-outs per tap in each round. After a round, the better half goes on to the next.
const TRIES = 4;

/// The move to play, or null if there is none.
pub fn choose(bot: Bot, s: *const State) ?usize {
    return switch (bot) {
        .greedy => greedy(s),
        .planner => plan(s),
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
    const before = remaining(s);
    var best: ?usize = null;
    var best_score: i64 = -1;
    var scored: rules.Mask = 0;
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
        if (s.cells[i].kind == .animal) {
            const group = s.groupAt(i);
            // Where a booster lands depends on the tap, so then every cell of the group is a choice of its own.
            if (rules.boosterFor(group.len) == .none) listed |= group.mask;
        }
        buffer[found] = .{ .move = @intCast(i) };
        found += 1;
    }
    if (found == 0) return null;
    var options = buffer[0..found];

    var attempt: u32 = 0;
    while (options.len > 1) {
        for (0..TRIES) |_| {
            // Every tap gets the same luck, so that only the taps differ. It is never the real luck of this game.
            const luck = mix(s.rng, attempt);
            attempt += 1;
            for (options) |*option| option.cost += tryOut(s, option.move, luck);
        }
        std.mem.sort(Option, options, {}, Option.cheaper);
        options = options[0 .. (options.len + 1) / 2];
    }
    return options[0].move;
}

/// Plays a tap and then greedily on. Returns about how many moves the win took or would take, in hundredths.
fn tryOut(s: *const State, move: usize, luck: u32) i64 {
    var copy = s.*;
    copy.rng = luck;
    copy.moves_left = DEPTH + 1; // even when fewer are left
    var used: i64 = 0;
    var next: ?usize = move;
    while (next) |tap| {
        _ = copy.play(tap, rules.silent);
        used += 1;
        if (copy.status != .playing) break;
        next = greedy(&copy);
    }
    return if (copy.status == .won) used * 100 else used * 100 + 100 + remaining(&copy) * 25;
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

test "a good player wins every level more often than not" {
    const games = 60;
    for (levels.all) |level| {
        var wins: usize = 0;
        for (1..games + 1) |seed| {
            if (movesToWin(.planner, &level, @intCast(seed * 99991), level.moves) != null) wins += 1;
        }
        errdefer std.debug.print("{s}: the planner wins {d} of {d}\n", .{ level.name, wins, games });
        try std.testing.expect(wins > games / 2);
    }
}
