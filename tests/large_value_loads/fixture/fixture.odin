package large_value_fixture

// Large enough for the check's 16 KiB threshold, like a Replay World frame.
Frame :: struct {
    tick:   u64,
    values: [4096]f32,
}

Pair :: struct {
    first, second: Frame,
    ok:            bool,
}

sample :: proc "contextless" (from: ^Frame) -> (first, second: Frame, ok: bool) {
    return from^, from^, true
}

// Multi-value assignments: each Frame is loaded whole before any is stored.
@(export)
assign_together :: proc "contextless" (out: ^Pair, from: ^Frame) {
    out.first, out.second, out.ok = sample(from)
}

@(export)
swap_together :: proc "contextless" (out: ^Pair) {
    out.first, out.second = out.second, out.first
}

// The same copies as a declaration and single assignments go through memory.
@(export)
assign_apart :: proc "contextless" (out: ^Pair, from: ^Frame) {
    first, second, ok := sample(from)
    out.first = first
    out.second = second
    out.ok = ok
}
