package replay

// Device state stays outside World. Any gate suppresses controls and discards
// buffered edges. Buttons held across a transition must be released before reuse.
Input_Block :: enum {
    Paused,
    Unfocused,
    Menu,
    Inspecting,
}

Input_Gates :: bit_set[Input_Block]

Control_Capture :: struct {
    buttons:    Buttons,
    suppressed: u64,
    blocked:    bool,
}

controls_capture :: proc(c: ^Control_Capture, held, pressed, released: u64, gates: Input_Gates = {}) {
    if gates != {} {
        c.buttons = {}
        c.suppressed |= held | pressed
        c.blocked = true
        return
    }

    if c.blocked {
        c.suppressed |= held | pressed
        c.blocked = false
    }

    mask := ~c.suppressed
    c.suppressed &= held | pressed
    buttons_set(&c.buttons, held & mask)
    c.buttons.pressed |= pressed & mask
    c.buttons.released |= released & mask
}

controls_consume :: proc(c: ^Control_Capture) {
    buttons_consume(&c.buttons)
}

// Use at an explicit local lifecycle boundary; same-epoch pause/menu transitions
// should use gates so a held button cannot become a fresh press.
controls_reset :: proc(c: ^Control_Capture) {
    c^ = {}
}

// Whether `button` is held or was pressed since the last consume, so a tap that
// begins and ends between two ticks still counts for one tick.
buttons_down :: proc(b: Buttons, button: u8) -> bool {
    bit := u64(1) << button
    return (b.held | b.pressed) & bit != 0
}

// The direction four held buttons point: x is -1 while only `left` is held and
// 1 while only `right` is held, y likewise from `up` (-1) and `down` (1), and 0
// when neither or both are held. Read from a Control_Capture, a direction held
// through a gate stays 0 until it is released, as any button does.
buttons_axis :: proc(b: Buttons, left, right, up, down: u8) -> [2]i8 {
    held :: proc(b: Buttons, button: u8) -> i8 {
        return i8(b.held >> button & 1)
    }

    return {held(b, right) - held(b, left), held(b, down) - held(b, up)}
}
