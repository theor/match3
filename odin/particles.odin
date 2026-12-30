package game

// Every loose bit and sparkle on the board. A port of src/particles.ts.

import "core:math"

@(private = "file")
Particle :: struct {
	x, y, vx, vy:       f32,
	age, life:          f32,
	size, long:         f32,
	turn, spin:         f32,
	gravity:            f32,
	color:              Color,
}
Particles :: [dynamic; 1500]Particle

bits: Particles // chips that tumble and fall, in flat bright colours
sparks: Particles // four-pointed stars
confetti: Particles // over the end screen, measured from the middle of the window

// Speed is the fastest, in cells per second. `long` stretches each bit: 1 is square, 3 a splinter.
// They start anywhere up to `spread` from the centre.
spray :: proc(
	into: ^Particles,
	x, y: f32,
	colors: []u32,
	count: int,
	speed: f32 = 4,
	size: f32 = 0.14,
	life: f32 = 0.6,
	gravity: f32 = 9,
	long: f32 = 1,
	spread: f32 = 0.25,
) {
	n := (count + 3) / 4 if calm else count
	for i in 0 ..< n {
		angle := (f32(i) + between(0, 1)) / f32(n) * 2 * math.PI
		v := speed * between(0.35, 1)
		from := between(0, spread)
		color := linear(colors[below(len(colors))])
		pale := between(0, 0.45)
		color.rgb += (1 - color.rgb) * pale
		append(
			into,
			Particle {
				x = x + math.cos(angle) * from,
				y = y + math.sin(angle) * from,
				vx = math.cos(angle) * v,
				vy = math.sin(angle) * v + gravity * 0.12, // a little hop before falling
				life = life * between(0.6, 1),
				size = size * between(0.55, 1),
				long = long,
				turn = between(0, 2 * math.PI),
				spin = between(-8, 8),
				gravity = gravity,
				color = color,
			},
		)
	}
}

update_particles :: proc(list: ^Particles, dt: f32) {
	slow := math.exp(-2.2 * dt)
	for i := 0; i < len(list); {
		p := &list[i]
		p.age += dt
		if p.age >= p.life {
			unordered_remove(list, i)
			continue
		}
		p.vx *= slow
		p.vy = p.vy * slow - p.gravity * dt
		p.x += p.vx * dt
		p.y += p.vy * dt
		p.turn += p.spin * dt
		i += 1
	}
}

@(private = "file")
size_of_particle :: proc(p: Particle) -> f32 {
	k := p.age / p.life
	return p.size * min(1, k * 12 + 0.4) * (1 - k * k * k)
}

@(private = "file")
put_bit :: proc(layer: Layer, p: Particle, at: Place) {
	size := size_of_particle(p)
	tumbled := turned(turned(at, p.turn * 0.8, 1, 2), p.turn * 0.6, 2, 0)
	put(layer, shape.bit, scaled(turned(tumbled, p.turn), size * p.long, size, size), p.color)
}

put_confetti :: proc() {
	for p in confetti do put_bit(.Front, p, moved(HERE, p.x, p.y, 11))
}

put_particles :: proc(board: Place) {
	prof("put_particles")
	for p in bits do put_bit(.Free, p, moved(board, p.x, p.y, 1.5))
	for p in sparks {
		size := size_of_particle(p)
		put(.Glow, shape.sparkle, scaled(turned(moved(board, p.x, p.y, 2.5), p.turn), size * p.long, size, size), p.color)
	}
}
