//! Measures how hard the levels are, by letting a bot play each one many times, and suggests move limits.
//!
//! npm run balance -- [level numbers] [options]
//!   --games N       games per level
//!   --smart         play with the bot that plans one tap ahead, instead of the greedy one
//!   --mcts N        play with the strongest bot, spending N try-outs on each move: fewer is a weaker player
//!   --target P      suggest the move limit that lets the bot win P% of its games; it plays with --mcts 300
//!                   unless told otherwise. 87-75 slides from the first level given to the last
//!   --apply         write the suggestions to levels.txt, for the levels given by number

const std = @import("std");
const levels = @import("levels.zig");
const bot = @import("bot.zig");

/// Games run on past the level's own limit, to see how many moves they would have needed.
const MOST_MOVES = 90;
const NEVER = MOST_MOVES + 1;

const Options = struct {
    games: usize = 0,
    player: ?bot.Bot = null,
    /// Win percentages for the first and the last level.
    target: ?[2]f64 = null,
    apply: bool = false,
    chosen: []const usize = &.{},
};

pub fn main(init: std.process.Init) !void {
    const arena = init.arena.allocator();
    var options = readOptions(arena, try init.minimal.args.toSlice(arena)) catch |err| switch (err) {
        error.BadArgument => std.process.exit(1), // already explained
        else => return err,
    };
    const player = options.player orelse if (options.target == null) bot.Bot.greedy else bot.Bot{ .mcts = 300 };
    if (options.games == 0) options.games = if (player == .greedy) 10_000 else 500;

    var buffer: [4096]u8 = undefined;
    var file: std.Io.File.Writer = .initStreaming(.stdout(), init.io, &buffer);
    const out = &file.interface;

    // Two cores stay free, so the computer remains usable.
    const threads = try arena.alloc(std.Thread, @max(1, (std.Thread.getCpuCount() catch 1) -| 2));
    const needed = try arena.alloc(u16, options.games);
    const start = std.Io.Timestamp.now(init.io, .awake);

    try out.print("{d} games per level, played by the {s} bot", .{ options.games, @tagName(player) });
    if (player == .mcts) try out.print(" with {d} try-outs per move", .{player.mcts});
    try out.writeAll(if (options.target == null)
        ". Moves needed to win a share of them:\n\n    level            limit   wins    50%  60%  70%  75%  80%  85%  90%   never\n"
    else
        ".\n\n    level            limit   wins   target   suggested limit   wins\n");

    var text: []const u8 = levels.source;
    var changes: usize = 0;
    for (options.chosen, 0..) |number, position| {
        const level = &levels.all[number - 1];
        for (threads, 0..) |*thread, first| thread.* = try .spawn(.{}, work, .{ player, level, needed, first, threads.len });
        for (threads) |thread| thread.join();

        if (options.target) |target| {
            const along = @as(f64, @floatFromInt(position)) / @as(f64, @floatFromInt(@max(1, options.chosen.len - 1)));
            const percent = target[0] + (target[1] - target[0]) * along;
            // Chosen on one half of the games and judged on the other, so its own luck can't flatter it.
            const half = needed.len / 2;
            const limit = limitFor(needed[0..half], percent);
            try out.print("{d:>3} {s:<16} {d:>5} {d:>5.1}%   {d:>5.1}%  ", .{ number, level.name, level.moves, share(needed, level.moves), percent });
            if (limit == NEVER) {
                try out.print("  none up to {d}\n", .{MOST_MOVES});
            } else {
                try out.print("{d:>10}         {d:>5.1}%\n", .{ limit, share(needed[half..], limit) });
                if (limit != level.moves) {
                    text = try levels.withMoves(arena, text, number, limit);
                    changes += 1;
                }
            }
        } else {
            try out.print("{d:>3} {s:<16} {d:>5} {d:>5.1}%  ", .{ number, level.name, level.moves, share(needed, level.moves) });
            const never = 100 - share(needed, MOST_MOVES);
            std.mem.sort(u16, needed, {}, std.sort.asc(u16));
            for ([_]usize{ 50, 60, 70, 75, 80, 85, 90 }) |percent| {
                const moves = needed[@min(needed.len - 1, needed.len * percent / 100)];
                if (moves == NEVER) try out.print("    -", .{}) else try out.print(" {d:>4}", .{moves});
            }
            try out.print("  {d:>5.1}%\n", .{never});
        }
        try out.flush();
    }
    const seconds = @as(f64, @floatFromInt(start.untilNow(init.io, .awake).toMilliseconds())) / 1000;
    const total: f64 = @floatFromInt(options.games * options.chosen.len);
    try out.print("\n{d:.0} games in {d:.2} s on {d} threads, {d:.0} per second\n", .{ total, seconds, threads.len, total / @max(seconds, 0.001) });

    if (options.apply) {
        const folder = std.Io.Dir.cwd();
        const now = try folder.readFileAlloc(init.io, "levels.txt", arena, .limited(1 << 20));
        if (!std.mem.eql(u8, now, levels.source)) {
            try out.writeAll("levels.txt changed in the meantime, so it was left alone. Run this again.\n");
            try out.flush();
            std.process.exit(1);
        }
        if (changes > 0) try folder.writeFile(init.io, .{ .sub_path = "levels.txt", .data = text });
        try out.print("{d} limits changed in levels.txt\n", .{changes});
    }
    try out.flush();
}

fn readOptions(arena: std.mem.Allocator, args: []const [:0]const u8) !Options {
    var options: Options = .{};
    var chosen: std.ArrayList(usize) = .empty;
    var a: usize = 1;
    while (a < args.len) : (a += 1) {
        const arg = args[a];
        const value: []const u8 = if (a + 1 < args.len) args[a + 1] else "";
        if (std.mem.eql(u8, arg, "--games")) {
            options.games = std.fmt.parseInt(usize, value, 10) catch 0;
            if (options.games < 2) return bad("--games needs a number from 2 up, not", value);
            a += 1;
        } else if (std.mem.eql(u8, arg, "--smart")) {
            options.player = .planner;
        } else if (std.mem.eql(u8, arg, "--mcts")) {
            const try_outs = std.fmt.parseInt(u32, value, 10) catch 0;
            if (try_outs < 1 or try_outs > bot.MOST_TRY_OUTS)
                return bad(std.fmt.comptimePrint("--mcts needs a number from 1 to {d}, not", .{bot.MOST_TRY_OUTS}), value);
            options.player = .{ .mcts = try_outs };
            a += 1;
        } else if (std.mem.eql(u8, arg, "--target")) {
            options.target = readTarget(value) orelse return bad("--target needs a percentage from 1 to 99, or two such as 87-75, not", value);
            a += 1;
        } else if (std.mem.eql(u8, arg, "--apply")) {
            options.apply = true;
        } else {
            const number = std.fmt.parseInt(usize, arg, 10) catch 0;
            if (number < 1 or number > levels.all.len)
                return bad(std.fmt.comptimePrint("Levels go from 1 to {d}. Not a level or an option:", .{levels.all.len}), arg);
            if (std.mem.indexOfScalar(usize, chosen.items, number) == null) try chosen.append(arena, number);
        }
    }
    if (options.apply and options.target == null) return bad("--apply needs a --target", "");
    if (options.apply and chosen.items.len == 0) return bad("--apply needs the numbers of the levels to change", "");
    if (chosen.items.len == 0) for (1..levels.all.len + 1) |number| try chosen.append(arena, number);
    options.chosen = chosen.items;
    return options;
}

fn bad(problem: []const u8, value: []const u8) error{BadArgument} {
    std.debug.print("{s} {s}\n", .{ problem, value });
    return error.BadArgument;
}

fn readTarget(text: []const u8) ?[2]f64 {
    const dash = std.mem.indexOfScalar(u8, text, '-');
    const first = std.fmt.parseInt(u8, text[0 .. dash orelse text.len], 10) catch return null;
    const last = if (dash) |at| std.fmt.parseInt(u8, text[at + 1 ..], 10) catch return null else first;
    if (first < 1 or first > 99 or last < 1 or last > 99) return null;
    return .{ @floatFromInt(first), @floatFromInt(last) };
}

/// Plays every game whose number is `first` plus a multiple of `stride`: the result never depends on the threads.
fn work(player: bot.Bot, level: *const levels.Level, needed: []u16, first: usize, stride: usize) void {
    var game = first;
    while (game < needed.len) : (game += stride) {
        const seed: u32 = @truncate((game + 1) * 99991);
        needed[game] = bot.movesToWin(player, level, seed, MOST_MOVES) orelse NEVER;
    }
}

/// The smallest limit that lets at least this percentage of the games be won, or NEVER.
fn limitFor(needed: []const u16, percent: f64) u16 {
    var limit: u16 = 1;
    while (limit <= MOST_MOVES) : (limit += 1) if (share(needed, limit) >= percent) return limit;
    return NEVER;
}

/// The percentage of games won within `limit` moves.
fn share(needed: []const u16, limit: u16) f64 {
    var won: usize = 0;
    for (needed) |moves| won += @intFromBool(moves <= limit);
    return @as(f64, @floatFromInt(won)) * 100 / @as(f64, @floatFromInt(needed.len));
}
