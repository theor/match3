//! Reads levels.txt while compiling, so a mistake in a level stops the build.

const std = @import("std");
const rules = @import("rules.zig");
const Mask = rules.Mask;

pub const Level = struct {
    name: []const u8,
    width: u8 = 0,
    height: u8 = 0,
    colors: u8 = 0,
    moves: u16 = 0,
    goal_count: u8 = 0,
    goals: [rules.MAX_GOALS]rules.Goal = undefined,
    crates: Mask = 0,
    holes: Mask = 0,
    frozen: Mask = 0,

    fn addGoal(l: *Level, target: u8, left: u32) !void {
        if (l.goal_count == rules.MAX_GOALS) return error.TooManyGoals;
        l.goals[l.goal_count] = .{ .target = target, .left = left };
        l.goal_count += 1;
    }
};

pub const all: [count(source)]Level = blk: {
    @setEvalBranchQuota(1_000_000);
    var out: [count(source)]Level = undefined;
    var rest: []const u8 = source;
    for (&out, 1..) |*level, number| {
        const start = std.mem.indexOf(u8, rest, marker).? + marker.len;
        const end = std.mem.indexOfPos(u8, rest, start, marker) orelse rest.len;
        level.* = parse(rest[start..end]) catch |err|
            @compileError(std.fmt.comptimePrint("levels.txt, level {d}: {s}", .{ number, @errorName(err) }));
        rest = rest[end..];
    }
    break :blk out;
};

pub const source = @embedFile("levels.txt");
const marker = "\nlevel ";
const animals = [_][]const u8{ "red panda", "cat", "frog", "penguin", "bunny" };

fn count(text: []const u8) usize {
    @setEvalBranchQuota(1_000_000);
    return std.mem.count(u8, text, marker);
}

/// The text of levels.txt with another move limit for one level, counted from 1. Nothing else changes.
pub fn withMoves(gpa: std.mem.Allocator, text: []const u8, number: usize, moves: u16) ![]u8 {
    var start: usize = 0;
    for (0..number) |_| {
        start = (std.mem.indexOfPos(u8, text, start, marker) orelse return error.NoSuchLevel) + marker.len;
    }
    const line_end = std.mem.indexOfScalarPos(u8, text, start, '\n') orelse text.len;
    const colon = std.mem.indexOfScalarPos(u8, text, start, ':') orelse return error.NoColonAfterName;
    const end = std.mem.indexOfPos(u8, text[0..line_end], colon, " moves") orelse return error.NoMoves;
    var digits = end;
    while (std.ascii.isDigit(text[digits - 1])) digits -= 1;
    return std.fmt.allocPrint(gpa, "{s}{d}{s}", .{ text[0..digits], moves, text[end..] });
}

test "a new move limit changes only that number" {
    const gpa = std.testing.allocator;
    const text = "Help\n\nlevel A: 4 animals, 16 moves, cat 9\n##\n\nlevel B: 16 moves, 5 animals, cat 16\n##\n";
    const changed = try withMoves(gpa, text, 2, 7);
    defer gpa.free(changed);
    try std.testing.expectEqualStrings("Help\n\nlevel A: 4 animals, 16 moves, cat 9\n##\n\nlevel B: 7 moves, 5 animals, cat 16\n##\n", changed);
    try std.testing.expectError(error.NoSuchLevel, withMoves(gpa, text, 3, 7));

    const whole = try withMoves(gpa, source, all.len, 123);
    defer gpa.free(whole);
    const last = std.mem.lastIndexOf(u8, whole, marker).? + marker.len;
    try std.testing.expectEqual(123, (try parse(whole[last..])).moves);
}

/// One level: "NAME: 5 animals, 24 moves, cat 20", then its drawing.
pub fn parse(text: []const u8) !Level {
    var lines = std.mem.splitScalar(u8, text, '\n');
    const header = std.mem.trim(u8, lines.first(), " \r");
    const colon = std.mem.indexOfScalar(u8, header, ':') orelse return error.NoColonAfterName;
    var level: Level = .{ .name = header[0..colon] };

    var rows: [rules.MAX_CELLS][]const u8 = undefined;
    while (lines.next()) |line| {
        const drawn = std.mem.trim(u8, line, " \r");
        if (drawn.len == 0) continue;
        if (level.height == 0) level.width = @intCast(drawn.len);
        if (drawn.len != level.width) return error.RowsOfDifferentLengths;
        if ((@as(usize, level.height) + 1) * level.width > rules.MAX_CELLS) return error.BoardTooBig;
        rows[level.height] = drawn;
        level.height += 1;
    }
    if (level.height == 0) return error.NoDrawing;
    for (rows[0..level.height], 0..) |drawn, from_top| {
        for (drawn, 0..) |ch, x| {
            const cell = rules.bit((level.height - 1 - from_top) * level.width + x);
            switch (ch) {
                '.' => {},
                '#' => level.crates |= cell,
                '*' => level.frozen |= cell,
                '_' => level.holes |= cell,
                else => return error.UnknownCell,
            }
        }
    }
    if (level.crates != 0) try level.addGoal(rules.CRATE_GOAL, @popCount(level.crates));
    if (level.frozen != 0) try level.addGoal(rules.ICE_GOAL, @popCount(level.frozen));

    var parts = std.mem.splitScalar(u8, header[colon + 1 ..], ',');
    while (parts.next()) |part| {
        const words = std.mem.trim(u8, part, " ");
        const space = std.mem.lastIndexOfScalar(u8, words, ' ') orelse return error.UnknownSetting;
        const before = words[0..space];
        const after = words[space + 1 ..];
        if (std.mem.eql(u8, after, "animals")) {
            level.colors = try std.fmt.parseInt(u8, before, 10);
        } else if (std.mem.eql(u8, after, "moves")) {
            level.moves = try std.fmt.parseInt(u16, before, 10);
        } else {
            const target = for (animals, 0..) |name, i| {
                if (std.mem.eql(u8, before, name)) break i;
            } else return error.UnknownGoal;
            try level.addGoal(@intCast(target), try std.fmt.parseInt(u32, after, 10));
        }
    }
    if (level.colors < 2 or level.colors > animals.len) return error.BadNumberOfAnimals;
    if (level.moves == 0) return error.NoMoves;
    if (level.goal_count == 0) return error.NoGoals;
    for (level.goals[0..level.goal_count]) |g| {
        if (g.target < animals.len and g.target >= level.colors) return error.GoalAnimalNotInLevel;
    }
    return level;
}
