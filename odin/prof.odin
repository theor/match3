package game

// Profiling in the spall format, see https://gravitymoth.com/spall/. core:prof/spall
// writes to a file as it goes, which the browser can't, so the events are kept in
// memory and handed over at the end. All of it is empty unless built with
// -define:PROFILE=true.
//
// A profiling build plays every scenario with a fixed time step, so the desktop
// and the web do the same work in the same frames, then writes the trace and stops.

import "base:intrinsics"
import "rules"
import sapp "sokol-odin/sokol/app"

PROFILE :: #config(PROFILE, false)

@(private = "file")
Stream_Header :: struct #packed {
	magic, version:  u64le,
	timestamp_scale: f64le, // nanoseconds a tick
	reserved:        u64le,
}
@(private = "file")
Buffer_Header :: struct #packed {
	size, tid, pid: u32le,
	first_ts:       u64le,
}
@(private = "file")
EVENTS :: size_of(Stream_Header) + size_of(Buffer_Header)

when PROFILE {
	@(private = "file")
	ROOM :: 8 << 20
} else {
	@(private = "file")
	ROOM :: EVENTS
}
@(private = "file")
trace: [ROOM]u8
@(private = "file")
head: int = EVENTS
@(private = "file")
open_scopes: int
@(private = "file")
done: bool
@(private = "file")
playing, frames: int

// Times the scope it is called in.
@(deferred_none = prof_end)
prof :: proc(name: string) {
	when PROFILE {
		// Room for this one, and for the ends of all that are open.
		if done || head + 300 + open_scopes * 9 > len(trace) do return
		now := u64le(platform_now_ns())
		put := [11]u8{0 = 3, 9 = u8(len(name))}
		intrinsics.unaligned_store((^u64le)(&put[1]), now)
		head += copy(trace[head:], put[:])
		head += copy(trace[head:], name)
		open_scopes += 1
	}
}

prof_end :: proc() {
	when PROFILE {
		if done || open_scopes == 0 do return
		put: [9]u8 = {0 = 4}
		intrinsics.unaligned_store((^u64le)(&put[1]), u64le(platform_now_ns()))
		head += copy(trace[head:], put[:])
		open_scopes -= 1
	}
}

// Starts the next scenario when one has ended, and writes the trace after the last.
prof_drive :: proc() {
	if !PROFILE || done do return
	{
		frames += 1
		if playing > 0 && screen != .Ended do return
		playing += 1
		speed = 2
		if ok, _ := watch_scenario(playing); ok do return
		done = true
		(^Stream_Header)(&trace[0])^ = {0x0BADF00D, 3, 1, 0}
		(^Buffer_Header)(&trace[size_of(Stream_Header)])^ = {size = u32le(head - EVENTS)}
		out: [dynamic; 64]u8
		append(&out, "profiled scenarios ")
		rules.put_number(&out, u32(playing - 1), 10)
		append(&out, ", frames ")
		rules.put_number(&out, u32(frames), 10)
		platform_profile_write(trace[:head], string(out[:]))
		sapp.request_quit()
	}
}
