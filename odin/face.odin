package game

// One animal's face, sitting on a tile. A port of the poses and habits in src/animals.ts.
// The random timing is only for show and never touches the game.

import "core:math"

// How far a face is from rest. Angles in radians, distances in tiles.
Pose :: struct {
	x, y, tilt:   f32,
	wide, tall:   f32,
	open:         f32, // 0 closed, 1 normal, above 1 wide open
	look:         f32,
	ear_l, ear_r: f32, // positive turns an ear outwards
}
REST :: Pose {
	wide = 1,
	tall = 1,
	open = 1,
}

@(private = "file")
Act :: enum u8 {
	None,
	Glance,
	Head_Tilt,
	Ear_Wiggle,
	Right_Ear,
	Left_Ear,
	Slow_Blink,
	Hop,
	Puff_Up,
	Waddle,
	Drop_Ear,
	Nose_Twitch,
}

// What each animal does now and then.
@(private = "file")
HABITS := [5][]Act {
	{.Glance, .Head_Tilt, .Ear_Wiggle}, // red panda
	{.Glance, .Right_Ear, .Left_Ear, .Slow_Blink}, // cat
	{.Glance, .Hop, .Puff_Up}, // frog
	{.Glance, .Waddle}, // penguin
	{.Glance, .Drop_Ear, .Nose_Twitch}, // bunny
}

@(private = "file")
SECONDS := [Act]f32 {
	.None        = 0,
	.Glance      = 1.3,
	.Head_Tilt   = 1.1,
	.Ear_Wiggle  = 0.7,
	.Right_Ear   = 0.45,
	.Left_Ear    = 0.45,
	.Slow_Blink  = 1.4,
	.Hop         = 0.5,
	.Puff_Up     = 0.9,
	.Waddle      = 1.2,
	.Drop_Ear    = 1,
	.Nose_Twitch = 0.6,
}

// `k` goes from 0 to 1 during the act.
@(private = "file")
act_pose :: proc(act: Act, k: f32) -> Pose {
	// 0 to 1 and back.
	bump :: proc(k: f32) -> f32 {return math.sin(k * math.PI)}
	// Swings `n` times, starting and ending gently.
	swing :: proc(k, n: f32) -> f32 {return math.sin(k * math.PI * 2 * n) * bump(k)}

	p := REST
	switch act {
	case .None:
	case .Glance:
		p.look = (0.035 if k < 0.5 else -0.035) * min(1, bump(math.mod(k * 2, 1)) * 3)
	case .Head_Tilt:
		p.tilt = 0.2 * min(1, bump(k) * 1.6)
		p.ear_l = 0.15 * bump(k)
	case .Ear_Wiggle:
		p.ear_l = 0.35 * swing(k, 3)
		p.ear_r = p.ear_l
	case .Right_Ear:
		p.ear_r = 0.45 * swing(k, 2)
	case .Left_Ear:
		p.ear_l = 0.45 * swing(k, 2)
	case .Slow_Blink:
		p.open = 1 - 0.92 * min(1, bump(k) * 1.8)
		p.tilt = 0.08 * bump(k)
	case .Hop:
		p.y = 0.09 * bump(k)
		p.tall = 1 + 0.1 * swing(k, 1)
		p.wide = 1 - 0.07 * swing(k, 1)
	case .Puff_Up:
		p.wide = 1 + 0.1 * abs(swing(k, 1))
		p.tall = 1 - 0.07 * abs(swing(k, 1))
	case .Waddle:
		p.tilt = 0.17 * swing(k, 2)
		p.x = -0.03 * swing(k, 2)
	case .Drop_Ear:
		p.ear_r = 0.55 * min(1, bump(k) * 1.5)
	case .Nose_Twitch:
		p.y = 0.018 * swing(k, 5)
		p.ear_l = 0.12 * swing(k, 2)
		p.ear_r = p.ear_l
	}
	return p
}

@(private = "file")
BLINK :: 0.15

Face :: struct {
	kind:                 int,
	pose:                 Pose,
	scared:               bool, // a blast is on its way to this tile
	frozen:               bool, // in ice: no blinking and no moving
	phase:                f32,
	next_blink, next_act: f64,
	act:                  Act,
	act_start:            f64,
}

new_face :: proc(kind: int) -> Face {
	return {kind = kind, pose = REST, phase = between(0, 2 * math.PI)}
}

// Blinks, breathes and now and then does something in character. `now` is in seconds.
idle :: proc(f: ^Face, now: f64) {
	wave :: proc(now, speed: f64, phase: f32) -> f32 {return f32(math.sin(now * speed + f64(phase)))}

	f.pose = REST
	if f.frozen do return
	if f.scared {
		f.pose.open = 1.3
		f.pose.x = 0 if calm else 0.018 * wave(now, 70, f.phase)
		f.pose.ear_l, f.pose.ear_r = 0.3, 0.3
		return
	}
	// Also true for a new face, so they don't all move at once.
	if now > f.next_blink + 1 do f.next_blink = now + f64(between(0.5, 5))
	if now > f.next_act + 1 && f.act == .None do f.next_act = now + f64(between(1, 12))

	if !calm {
		if f.act == .None && now >= f.next_act {
			f.act = HABITS[f.kind][below(len(HABITS[f.kind]))]
			f.act_start = now
		}
		if f.act != .None {
			k := f32(now - f.act_start) / SECONDS[f.act]
			if k < 1 {
				f.pose = act_pose(f.act, k)
			} else {
				f.act = .None
				f.next_act = now + f64(between(5, 14))
			}
		}
		breath := 0.014 * wave(now, 2.4, f.phase)
		f.pose.wide -= breath * 0.5
		f.pose.tall += breath
	}

	if now >= f.next_blink {
		k := f32(now - f.next_blink) / BLINK
		if k < 1 do f.pose.open = min(f.pose.open, abs(k * 2 - 1))
		else do f.next_blink = now + (0.12 if between(0, 1) < 0.2 else f64(between(2, 6))) // sometimes twice in a row
	}
}

put_face :: proc(layer: Layer, kind: int, p: Pose, at: Place) {
	body := scaled(turned(moved(at, p.x, p.y), p.tilt), p.wide, p.tall, 1)
	put(layer, shape.head[kind], body)
	put(layer, shape.eyes[kind], scaled(moved(body, p.look, eye_y[kind]), max(1, p.open), max(0.08, p.open), 1))
	ear := ear_at[kind]
	if ear.x == 0 do return
	put(layer, shape.ears[kind][0], turned(moved(body, -ear.x, ear.y), p.ear_l))
	put(layer, shape.ears[kind][1], turned(moved(body, ear.x, ear.y), -p.ear_r))
}

// ---------- Randomness that is only for show. The game's own is in rules.State, so replays stay exact. ----------

@(private = "file")
chance: u32 = 1

seed_chance :: proc(seed: u32) {
	chance = seed
}

between :: proc(low, high: f32) -> f32 {
	chance += 0x6d2b79f5
	t := chance
	t = (t ~ (t >> 15)) * (t | 1)
	t ~= t + (t ~ (t >> 7)) * (t | 61)
	return low + f32((t ~ (t >> 14)) >> 8) / (1 << 24) * (high - low)
}

below :: proc(n: int) -> int {
	return min(int(between(0, f32(n))), n - 1)
}
