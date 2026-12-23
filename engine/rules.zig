//! The whole game, with no rendering or clock. Built as WASM for the game and natively for balancing.
//! Same level + same seed + same moves = same board, always. To keep it that way:
//!  - every random choice goes through State.randomInt
//!  - integers only, and loops run in a fixed order
//!  - bump RULES_VERSION in src/rules.ts when a change here or in levels.txt would alter old replays
//!
//! Functions that change the board take a `sink`, which is told what happens so the game can animate it.
//! Simulations pass `silent`, which compiles to nothing.

const std = @import("std");
const Level = @import("levels.zig").Level;

pub const MAX_CELLS = 128;
pub const MAX_GOALS = 8;

/// One bit per cell. Row by row from the bottom: index = y * width + x.
pub const Mask = u128;

pub inline fn bit(i: usize) Mask {
    return @as(Mask, 1) << @intCast(i);
}

pub const Kind = enum(u3) { none, animal, rocket_h, rocket_v, bomb, disco, crate };

pub const Tile = packed struct(u32) {
    kind: Kind,
    color: u3 = 0,
    /// An animal in ice: the first blast only thaws it. It falls like any other.
    frozen: bool = false,
    id: u25 = 0,

    pub const empty: Tile = .{ .kind = .none };

    pub fn isBooster(t: Tile) bool {
        return switch (t.kind) {
            .rocket_h, .rocket_v, .bomb, .disco => true,
            else => false,
        };
    }

    /// Whether two touching tiles belong to the same group.
    fn joins(a: Tile, b: Tile) bool {
        if (a.isBooster()) return b.isBooster();
        return a.kind == .animal and b.kind == .animal and a.color == b.color;
    }
};

/// What a goal counts: an animal's colour, or one of these.
pub const CRATE_GOAL = 8;
pub const ICE_GOAL = 9;
pub const Goal = struct { target: u8, left: u32 };

pub const Status = enum(u8) { playing, won, lost };

pub const Event = enum(u32) {
    /// id, index, tick
    cleared,
    /// id, index, tick
    thawed,
    /// kind, index, tick
    blast,
    /// index, tile
    created,
    /// The clear step is complete.
    clear_done,
    transform_begin,
    /// index, tile
    transformed,
    fall_begin,
    /// id, index
    moved,
    /// tile, index, fromY
    spawned,
    shuffle_begin,
    /// id, index
    shuffled,
};

pub const Silent = struct {
    pub inline fn emit(_: Silent, _: Event, _: usize, _: usize, _: usize) void {}
};
pub const silent: Silent = .{};

inline fn raw(t: Tile) usize {
    return @as(u32, @bitCast(t));
}

pub const Group = struct {
    /// In the order they are reached from the tapped cell.
    cells: [MAX_CELLS]u8 = undefined,
    len: usize = 0,
    mask: Mask = 0,

    pub fn slice(g: *const Group) []const u8 {
        return g.cells[0..g.len];
    }
    fn add(g: *Group, i: usize) void {
        g.cells[g.len] = @intCast(i);
        g.len += 1;
        g.mask |= bit(i);
    }
};

const Neighbors = struct {
    cells: [4]u8 = undefined,
    len: usize = 0,

    fn slice(n: *const Neighbors) []const u8 {
        return n.cells[0..n.len];
    }
    fn add(n: *Neighbors, i: usize) void {
        n.cells[n.len] = @intCast(i);
        n.len += 1;
    }
};

pub const Booster = enum(u8) { none, rocket, bomb, disco };

pub fn boosterFor(group_size: usize) Booster {
    if (group_size >= 9) return .disco;
    if (group_size >= 7) return .bomb;
    if (group_size >= 5) return .rocket;
    return .none;
}

pub const State = struct {
    rng: u32,
    next_id: u32 = 1,
    width: usize,
    height: usize,
    colors: u32,
    moves_left: u32,
    status: Status = .playing,
    goal_count: usize = 0,
    goals: [MAX_GOALS]Goal = undefined,
    /// Cells that are not part of the board.
    holes: Mask = 0,
    cells: [MAX_CELLS]Tile = @splat(.empty),

    // ---------- Setup ----------

    pub fn init(level: *const Level, seed: u32) State {
        var s: State = .{
            .rng = seed,
            .width = level.width,
            .height = level.height,
            .colors = level.colors,
            .moves_left = level.moves,
            .goal_count = level.goal_count,
            .goals = level.goals,
            .holes = level.holes,
        };
        for (0..s.count()) |i| {
            if (level.crates & bit(i) != 0) s.cells[i] = s.newTile(.crate, 0);
        }
        for (0..s.count()) |i| {
            if (s.cells[i].kind != .none or s.holes & bit(i) != 0) continue;
            s.cells[i] = s.newTile(.animal, s.randomInt(s.colors));
            s.cells[i].frozen = level.frozen & bit(i) != 0;
        }
        s.shuffleIfStuck(silent);
        return s;
    }

    pub inline fn count(s: *const State) usize {
        return s.width * s.height;
    }

    /// mulberry32: 32-bit integer maths, identical on every device.
    fn randomInt(s: *State, n: u32) u32 {
        s.rng +%= 0x6d2b79f5;
        var t = s.rng;
        t = (t ^ (t >> 15)) *% (t | 1);
        t ^= t +% (t ^ (t >> 7)) *% (t | 61);
        return (t ^ (t >> 14)) % n;
    }

    fn newTile(s: *State, kind: Kind, color: u32) Tile {
        defer s.next_id += 1;
        return .{ .kind = kind, .color = @intCast(color), .id = @truncate(s.next_id) };
    }

    // ---------- Looking at the board ----------

    fn neighbors(s: *const State, i: usize) Neighbors {
        const x = i % s.width;
        var out: Neighbors = .{};
        if (x > 0) out.add(i - 1);
        if (x < s.width - 1) out.add(i + 1);
        if (i >= s.width) out.add(i - s.width);
        if (i + s.width < s.count()) out.add(i + s.width);
        return out;
    }

    /// The touching animals of one kind, or the touching boosters, around a cell.
    pub fn groupAt(s: *const State, start: usize) Group {
        var out: Group = .{};
        if (start >= s.count()) return out;
        const first = s.cells[start];
        if (first.kind == .none or first.kind == .crate) return out;
        out.add(start);
        var k: usize = 0;
        while (k < out.len) : (k += 1) {
            for (s.neighbors(out.cells[k]).slice()) |n| {
                if (out.mask & bit(n) == 0 and first.joins(s.cells[n])) out.add(n);
            }
        }
        return out;
    }

    pub fn canTap(s: *const State, i: usize) bool {
        if (s.status != .playing or i >= s.count()) return false;
        const tile = s.cells[i];
        if (tile.isBooster()) return true;
        for (s.neighbors(i).slice()) |n| if (tile.joins(s.cells[n])) return true;
        return false;
    }

    fn isStuck(s: *const State) bool {
        for (0..s.count()) |i| {
            const tile = s.cells[i];
            if (tile.isBooster()) return false;
            if ((i + 1) % s.width != 0 and tile.joins(s.cells[i + 1])) return false;
            if (i + s.width < s.count() and tile.joins(s.cells[i + s.width])) return false;
        }
        return true;
    }

    // ---------- Playing a move ----------

    /// Plays a tap on a cell. Returns false if the tap does nothing.
    pub fn play(s: *State, index: usize, sink: anytype) bool {
        if (!s.canTap(index)) return false;
        s.blast(index, sink);
        s.settle(sink);
        return true;
    }

    /// The first half of a move: everything that clears. All goal progress happens here.
    /// Only for a cell that can be tapped.
    pub fn blast(s: *State, index: usize, sink: anytype) void {
        s.moves_left -= 1;
        if (s.cells[index].isBooster()) {
            var firing: Firing(@TypeOf(sink)) = .{ .s = s, .sink = sink };
            firing.run(index);
        } else s.clearGroup(index, sink);
        sink.emit(.clear_done, 0, 0, 0);
    }

    fn settle(s: *State, sink: anytype) void {
        s.fall(sink);
        for (s.goals[0..s.goal_count]) |g| {
            if (g.left != 0) break;
        } else {
            s.status = .won;
            return;
        }
        if (s.moves_left == 0) s.status = .lost else s.shuffleIfStuck(sink);
    }

    fn countGoal(s: *State, target: u8) void {
        for (s.goals[0..s.goal_count]) |*g| {
            if (g.target != target) continue;
            g.left -|= 1;
            return;
        }
    }

    /// Breaks the ice around an animal and counts it towards the goals.
    fn thaw(s: *State, i: usize) Tile {
        s.cells[i].frozen = false;
        s.countGoal(ICE_GOAL);
        return s.cells[i];
    }

    /// Empties a cell and counts it towards the goals.
    fn remove(s: *State, i: usize) Tile {
        const tile = s.cells[i];
        s.cells[i] = .empty;
        if (tile.kind == .crate) s.countGoal(CRATE_GOAL);
        if (tile.kind == .animal) s.countGoal(tile.color);
        return tile;
    }

    fn randomRocket(s: *State) Kind {
        return if (s.randomInt(2) != 0) .rocket_h else .rocket_v;
    }

    fn clearGroup(s: *State, index: usize, sink: anytype) void {
        const color = s.cells[index].color;
        const group = s.groupAt(index);
        var crates: Group = .{};
        for (group.slice()) |i| for (s.neighbors(i).slice()) |n| {
            if (s.cells[n].kind == .crate and crates.mask & bit(n) == 0) crates.add(n);
        };

        // Frozen animals only thaw, and don't count towards a booster.
        var cleared: usize = 0;
        var at: usize = 0; // the tapped cell, or the nearest one that wasn't frozen
        for (group.slice()) |i| {
            if (s.cells[i].frozen) {
                sink.emit(.thawed, s.thaw(i).id, i, 0);
                continue;
            }
            if (cleared == 0) at = i;
            cleared += 1;
            sink.emit(.cleared, s.remove(i).id, i, 0);
        }
        for (crates.slice()) |i| sink.emit(.cleared, s.remove(i).id, i, 1);

        const kind: Kind = switch (boosterFor(cleared)) {
            .none => return,
            .rocket => s.randomRocket(),
            .bomb => .bomb,
            .disco => .disco,
        };
        s.cells[at] = s.newTile(kind, color);
        sink.emit(.created, at, raw(s.cells[at]), 0);
    }

    /// Drops everything into the gaps and refills each column from its own top.
    /// Crates stay put and shelter what is below. Tiles pass behind holes.
    fn fall(s: *State, sink: anytype) void {
        sink.emit(.fall_begin, 0, 0, 0);
        for (0..s.width) |x| {
            var column: [MAX_CELLS]u8 = undefined; // the cells of this column that exist, from the bottom
            var len: usize = 0;
            for (0..s.height) |y| {
                const i = y * s.width + x;
                if (s.holes & bit(i) != 0) continue;
                column[len] = @intCast(i);
                len += 1;
            }
            if (len == 0) continue;

            var free: usize = 0;
            for (column[0..len], 0..) |index, k| {
                const tile = s.cells[index];
                if (tile.kind == .none) continue;
                if (tile.kind == .crate) {
                    free = k;
                } else if (free != k) {
                    s.cells[index] = .empty;
                    s.cells[column[free]] = tile;
                    sink.emit(.moved, tile.id, column[free], 0);
                }
                free += 1;
            }
            const top = column[len - 1] / s.width;
            for (column[free..len], 1..) |index, k| {
                const tile = s.newTile(.animal, s.randomInt(s.colors));
                s.cells[index] = tile;
                sink.emit(.spawned, raw(tile), index, top + k);
            }
        }
    }

    fn shuffleIfStuck(s: *State, sink: anytype) void {
        if (!s.isStuck()) return;
        var spots: [MAX_CELLS]u8 = undefined;
        var len: usize = 0;
        for (0..s.count()) |i| {
            if (s.cells[i].kind != .animal or s.cells[i].frozen) continue;
            spots[len] = @intCast(i);
            len += 1;
        }
        var attempt: usize = 0;
        while (attempt < 50 and s.isStuck()) : (attempt += 1) {
            var k = len;
            while (k > 1) : (k -= 1) {
                const j = s.randomInt(@intCast(k));
                std.mem.swap(Tile, &s.cells[spots[k - 1]], &s.cells[spots[j]]);
            }
        }
        sink.emit(.shuffle_begin, 0, 0, 0);
        for (spots[0..len]) |i| sink.emit(.shuffled, s.cells[i].id, i, 0);
    }
};

/// Setting off boosters, and everything they set off in turn.
fn Firing(comptime Sink: type) type {
    return struct {
        s: *State,
        sink: Sink,
        queue: [MAX_CELLS]struct { kind: Kind, color: u3, index: u8, tick: u32 } = undefined,
        queued: usize = 0,
        thawed: Mask = 0,

        const Self = @This();

        fn distance(a: usize, b: usize) usize {
            return if (a > b) a - b else b - a;
        }

        /// Ice takes the blast for its animal, and protects it for the rest of the move.
        fn shielded(f: *Self, i: usize, tick: usize) bool {
            if (f.thawed & bit(i) != 0) return true;
            if (!f.s.cells[i].frozen) return false;
            f.thawed |= bit(i);
            f.sink.emit(.thawed, f.s.thaw(i).id, i, tick);
            return true;
        }

        fn hit(f: *Self, i: usize, tick: usize) void {
            if (f.s.cells[i].kind == .none or f.shielded(i, tick)) return;
            const tile = f.s.remove(i);
            f.sink.emit(.cleared, tile.id, i, tick);
            if (!tile.isBooster()) return;
            f.queue[f.queued] = .{ .kind = tile.kind, .color = tile.color, .index = @intCast(i), .tick = @intCast(tick + 1) };
            f.queued += 1;
        }

        fn row(f: *Self, x: usize, y: usize, tick: usize) void {
            f.sink.emit(.blast, @intFromEnum(Kind.rocket_h), y * f.s.width + x, tick);
            for (0..f.s.width) |k| f.hit(y * f.s.width + k, tick + distance(k, x));
        }

        fn col(f: *Self, x: usize, y: usize, tick: usize) void {
            f.sink.emit(.blast, @intFromEnum(Kind.rocket_v), y * f.s.width + x, tick);
            for (0..f.s.height) |k| f.hit(k * f.s.width + x, tick + distance(k, y));
        }

        fn square(f: *Self, x: usize, y: usize, radius: usize, tick: usize) void {
            f.sink.emit(.blast, @intFromEnum(Kind.bomb), y * f.s.width + x, tick);
            for (y -| radius..@min(f.s.height, y + radius + 1)) |yy|
                for (x -| radius..@min(f.s.width, x + radius + 1)) |xx|
                    f.hit(yy * f.s.width + xx, tick + @max(distance(xx, x), distance(yy, y)));
        }

        fn run(f: *Self, index: usize) void {
            const s = f.s;
            const group = s.groupAt(index);
            if (group.len == 1) f.hit(index, 0) else f.merge(index, &group);

            var k: usize = 0;
            while (k < f.queued) : (k += 1) {
                const b = f.queue[k];
                const x = b.index % s.width;
                const y = b.index / s.width;
                switch (b.kind) {
                    .rocket_h => f.row(x, y, b.tick),
                    .rocket_v => f.col(x, y, b.tick),
                    .bomb => f.square(x, y, 1, b.tick),
                    .disco => {
                        f.sink.emit(.blast, @intFromEnum(Kind.disco), b.index, b.tick);
                        for (0..s.count()) |i| {
                            if (s.cells[i].kind == .animal and s.cells[i].color == b.color) f.hit(i, b.tick + 1);
                        }
                    },
                    .none, .animal, .crate => unreachable,
                }
            }
        }

        /// Touching boosters merge: the strongest two decide what happens.
        fn merge(f: *Self, index: usize, group: *const Group) void {
            const s = f.s;
            const x = index % s.width;
            const y = index / s.width;
            var discos: usize = 0;
            var bombs: usize = 0;
            var disco_color: u3 = 0;
            for (group.slice()) |i| {
                const tile = s.remove(i);
                f.sink.emit(.cleared, tile.id, i, 0);
                if (tile.kind == .bomb) bombs += 1;
                if (tile.kind != .disco) continue;
                if (discos == 0) disco_color = tile.color;
                discos += 1;
            }

            if (discos >= 2) {
                f.sink.emit(.blast, @intFromEnum(Kind.disco), index, 1);
                for (0..s.count()) |i| {
                    const tick = 1 + @max(distance(i % s.width, x), distance(i / s.width, y));
                    if (s.cells[i].kind == .none or f.shielded(i, tick)) continue;
                    f.sink.emit(.cleared, s.remove(i).id, i, tick);
                }
            } else if (discos == 1) {
                // Every animal of the disco's colour turns into the other booster, then they all go off.
                var targets: Group = .{};
                for (0..s.count()) |i| {
                    if (s.cells[i].kind == .animal and s.cells[i].color == disco_color and !f.shielded(i, 1)) targets.add(i);
                }
                f.sink.emit(.transform_begin, 0, 0, 0);
                for (targets.slice()) |i| {
                    var tile = s.remove(i); // counts towards the goal
                    tile.kind = if (bombs > 0) .bomb else s.randomRocket();
                    s.cells[i] = tile;
                    f.sink.emit(.transformed, i, raw(tile), 0);
                }
                f.sink.emit(.blast, @intFromEnum(Kind.disco), index, 0);
                for (targets.slice(), 1..) |i, tick| f.hit(i, tick);
            } else if (bombs >= 2) {
                f.square(x, y, 2, 1);
            } else if (bombs == 1) {
                for (0..3) |d| { // three rows and three columns, one at a time
                    if (y + d >= 1 and y + d - 1 < s.height) f.row(x, y + d - 1, 1);
                    if (x + d >= 1 and x + d - 1 < s.width) f.col(x + d - 1, y, 1);
                }
            } else {
                f.row(x, y, 1);
                f.col(x, y, 1);
            }
        }
    };
}
