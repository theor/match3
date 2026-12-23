//! A player for measuring levels. Greedy: it prefers boosters, crates, ice and goal animals,
//! and never thinks further than the current tap.

const std = @import("std");
const rules = @import("rules.zig");
const levels = @import("levels.zig");
const State = rules.State;

/// The move to play, or null if there is none.
pub fn choose(s: *const State) ?usize {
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

fn remaining(s: *const State) i64 {
    var sum: i64 = 0;
    for (s.goals[0..s.goal_count]) |g| sum += @as(i64, g.left) * @as(i64, if (g.target >= rules.CRATE_GOAL) 3 else 1);
    return sum;
}

/// Plays until the level is won, and returns the number of moves it took, or null if it needed more than `limit`.
pub fn movesToWin(level: *const levels.Level, seed: u32, limit: u16) ?u16 {
    var s: State = .init(level, seed);
    s.moves_left = limit;
    while (s.status == .playing) {
        const move = choose(&s) orelse return null;
        _ = s.play(move, rules.silent);
    }
    return if (s.status == .won) limit - @as(u16, @intCast(s.moves_left)) else null;
}

test "every level is winnable but not free" {
    const games = 400;
    for (levels.all) |level| {
        var wins: usize = 0;
        for (1..games + 1) |seed| {
            if (movesToWin(&level, @intCast(seed * 99991), level.moves) != null) wins += 1;
        }
        errdefer std.debug.print("{s}: the bot wins {d} of {d}\n", .{ level.name, wins, games });
        try std.testing.expect(wins > games / 5);
    }
}
