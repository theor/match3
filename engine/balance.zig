//! Measures how hard the levels are, by letting the bot play each one thousands of times.
//! npm run balance -- [level numbers] [--games N] [--smart]
//! --smart uses the bot that plans ahead: much closer to a good player, but about 300 times slower.

const std = @import("std");
const levels = @import("levels.zig");
const bot = @import("bot.zig");

/// Games run on past the level's own limit, to see how many moves they would have needed.
const MOST_MOVES = 90;
const NEVER = MOST_MOVES + 1;

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    var games: usize = 0;
    var player: bot.Bot = .greedy;
    var chosen: std.ArrayList(usize) = .empty;
    const args = try init.minimal.args.toSlice(arena);
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        if (std.mem.eql(u8, args[a], "--games") and a + 1 < args.len) {
            a += 1;
            games = std.fmt.parseInt(usize, args[a], 10) catch 0;
            if (games == 0) return usage(args[a]);
        } else if (std.mem.eql(u8, args[a], "--smart")) {
            player = .planner;
        } else {
            const number = std.fmt.parseInt(usize, args[a], 10) catch 0;
            if (number < 1 or number > levels.all.len) return usage(args[a]);
            try chosen.append(arena, number);
        }
    }
    if (chosen.items.len == 0) for (1..levels.all.len + 1) |number| try chosen.append(arena, number);

    if (games == 0) games = if (player == .greedy) 10_000 else 500;

    var buffer: [4096]u8 = undefined;
    var file: std.Io.File.Writer = .initStreaming(.stdout(), init.io, &buffer);
    const out = &file.interface;

    // Two cores stay free, so the computer remains usable.
    const workers = @max(1, (std.Thread.getCpuCount() catch 1) -| 2);
    const threads = try arena.alloc(std.Thread, workers);
    const needed = try arena.alloc(u16, games);
    const start = std.Io.Timestamp.now(init.io, .awake);

    try out.print("{d} games per level. Moves needed for the {s} bot to win a share of its games:\n\n", .{ games, @tagName(player) });
    try out.print("    level            limit   wins    50%  60%  70%  75%  80%  85%  90%   never\n", .{});
    for (chosen.items) |number| {
        const level = &levels.all[number - 1];
        for (threads, 0..) |*thread, first| thread.* = try .spawn(.{}, work, .{ player, level, needed, first, workers });
        for (threads) |thread| thread.join();

        std.mem.sort(u16, needed, {}, std.sort.asc(u16));
        try out.print("{d:>3} {s:<16} {d:>5} {d:>5.1}%  ", .{ number, level.name, level.moves, share(needed, level.moves) });
        for ([_]usize{ 50, 60, 70, 75, 80, 85, 90 }) |percent| {
            const moves = needed[@min(games - 1, games * percent / 100)];
            if (moves == NEVER) try out.print("    -", .{}) else try out.print(" {d:>4}", .{moves});
        }
        try out.print("  {d:>5.1}%\n", .{100 - share(needed, MOST_MOVES)});
        try out.flush();
    }
    const seconds = @as(f64, @floatFromInt(start.untilNow(init.io, .awake).toMilliseconds())) / 1000;
    const total: f64 = @floatFromInt(games * chosen.items.len);
    try out.print("\n{d:.0} games in {d:.2} s on {d} threads, {d:.0} per second\n", .{ total, seconds, workers, total / @max(seconds, 0.001) });
    try out.flush();
}

fn usage(bad: []const u8) error{BadArgument} {
    std.debug.print("Can't use \"{s}\". Give level numbers from 1 to {d}, and --games N or --smart if you like.\n", .{ bad, levels.all.len });
    return error.BadArgument;
}

/// Plays every game whose number is `first` plus a multiple of `stride`: the result never depends on the threads.
fn work(player: bot.Bot, level: *const levels.Level, needed: []u16, first: usize, stride: usize) void {
    var game = first;
    while (game < needed.len) : (game += stride) {
        const seed: u32 = @truncate((game + 1) * 99991);
        needed[game] = bot.movesToWin(player, level, seed, MOST_MOVES) orelse NEVER;
    }
}

/// The percentage of games won within `limit` moves.
fn share(sorted: []const u16, limit: u16) f64 {
    var won: usize = 0;
    while (won < sorted.len and sorted[won] <= limit) won += 1;
    return @as(f64, @floatFromInt(won)) * 100 / @as(f64, @floatFromInt(sorted.len));
}
