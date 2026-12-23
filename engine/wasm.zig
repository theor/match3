//! What src/rules.ts can call. The board travels both ways through `board`, and lists come back in `out`.
//! The layout of both is repeated in src/rules.ts.

const rules = @import("rules.zig");
const levels = @import("levels.zig");

const HEADER = 9;
const CELLS = HEADER + 2 * rules.MAX_GOALS;
/// The kind that marks a cell as not part of the board.
const HOLE = 7;

/// rng, nextId, width, height, colors, movesLeft, status, goals, 0, then each goal's target and
/// count, then a tile per cell: kind (3 bits), colour (3), frozen (1), id (25).
var board: [CELLS + rules.MAX_CELLS]u32 = undefined;
/// Events of four numbers each, or the cells of a group.
var out: [4 * 1024]u32 = undefined;

const Recorder = struct {
    len: *u32,

    pub fn emit(r: Recorder, event: rules.Event, a: usize, b: usize, c: usize) void {
        out[r.len.*..][0..4].* = .{ @intFromEnum(event), a, b, c };
        r.len.* += 4;
    }
};

fn load() rules.State {
    var s: rules.State = .{
        .rng = board[0],
        .next_id = board[1],
        .width = board[2],
        .height = board[3],
        .colors = board[4],
        .moves_left = board[5],
        .status = @enumFromInt(board[6]),
        .goal_count = board[7],
    };
    for (s.goals[0..s.goal_count], 0..) |*g, i| {
        g.* = .{ .target = @intCast(board[HEADER + 2 * i]), .left = board[HEADER + 2 * i + 1] };
    }
    for (0..s.count()) |i| {
        const cell = board[CELLS + i];
        if (cell & 7 == HOLE) s.holes |= rules.bit(i) else s.cells[i] = @bitCast(cell);
    }
    return s;
}

fn save(s: *const rules.State) void {
    board[0..HEADER].* = .{
        s.rng,        s.next_id,             s.width,      s.height, s.colors,
        s.moves_left, @intFromEnum(s.status), s.goal_count, 0,
    };
    for (s.goals[0..s.goal_count], 0..) |g, i| {
        board[HEADER + 2 * i] = g.target;
        board[HEADER + 2 * i + 1] = g.left;
    }
    for (0..s.count()) |i| {
        board[CELLS + i] = if (s.holes & rules.bit(i) != 0) HOLE else @bitCast(s.cells[i]);
    }
}

export fn boardAddress() *u32 {
    return &board[0];
}
export fn outAddress() *u32 {
    return &out[0];
}
export fn levelCount() u32 {
    return levels.all.len;
}
export fn boosterFor(group_size: u32) u32 {
    return @intFromEnum(rules.boosterFor(group_size));
}

/// Puts a new game on the board. `level` counts from 1.
export fn create(level: u32, seed: u32) void {
    const s: rules.State = .init(&levels.all[level - 1], seed);
    save(&s);
}

/// Returns how many cells of `out` hold the group.
export fn group(index: u32) u32 {
    const found = load().groupAt(index);
    for (found.slice(), 0..) |cell, i| out[i] = cell;
    return found.len;
}

export fn canTap(index: u32) bool {
    return load().canTap(index);
}

/// Returns how much of `out` the events fill, or 0 if the tap does nothing.
export fn play(index: u32) u32 {
    var s = load();
    var len: u32 = 0;
    if (!s.play(index, Recorder{ .len = &len })) return 0;
    save(&s);
    return len;
}
