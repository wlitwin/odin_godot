package replay_godot_shell

import "core:fmt"
import "core:strings"
import gd "godot:godot"
import r "godot:replay"
import net "godot:replay/net"
import sc "godot:replay/schema"
import rgd "godot:replay/godot"

// The save field and the browser save slot. On web builds a solo run saves
// to a browser slot named by the save field and owned by the player's
// identity: the slot key is save/<profile hash>/<slot>. Native builds leave
// the file path in the save field to the game's own file save.

// save_path returns the trimmed save field: a file path on native builds, a
// slot name on web. Temp-allocated.
save_path :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> string {
    value := gd.line_edit_get_text(s.ui.save_path)
    defer gd.free_string(value)
    return strings.clone(strings.trim_space(gd.gd_string_to_odin(value)), context.temp_allocator)
}

// save answers the Save button for the saves the shell owns: a party Room
// publishes its checkpoint, and a solo run on web writes the browser slot.
// It returns whether the save started; the result arrives later in the save
// notice and in saved_tick. The game checks that the local peer is the
// unfenced authority before calling it.
save :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    session: ^rgd.Session(S, C, A, E, N),
    room: ^rgd.Room(S, C, A, E, N),
) -> bool {
    if room.ready {
        return s.party_enabled && rgd.room_save(room) == .None
    }

    key, valid := slot_key(s)

    if !valid || key != s.slot.key || session.role != .Solo || !rgd.browser_checkpoint_save(&s.slot, session) {
        gd.set_string(s.ui.save_notice, "text", "This slot is unavailable. Choose another slot or reload.")
        return false
    }

    gd.set_string(s.ui.save_notice, "text", "Saving…")
    return true
}

// saved_checkpoint returns the browser slot's checkpoint when it can resume a
// run in `role`: a solo resume of the slot the save field names, read
// without error. The checkpoint stays owned by the slot; restore from it
// before the next frame.
saved_checkpoint :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    role: rgd.Session_Role,
) -> (
    ^net.Checkpoint(S, C, A, N),
    bool,
) {
    key, valid := slot_key(s)

    if !valid || key != s.slot.key || role != .Solo || s.slot.phase != .Ready || !s.slot.has_checkpoint {
        return nil, false
    }

    return &s.slot.checkpoint, true
}

// browser_save_probe answers a test or tool query about the browser slot;
// unknown keys answer -1.
browser_save_probe :: proc(s: ^Shell($S, $C, $A, $E, $N), key: string) -> gd.Int {
    slot := &s.slot

    switch key {
    case "phase":
        return gd.Int(slot.phase)
    case "has":
        return gd.Int(slot.has_checkpoint)
    case "revision":
        return gd.Int(slot.revision)
    case "receipt":
        return gd.Int(slot.receipt_serial)
    case "success":
        return gd.Int(slot.last_success)
    case "error":
        return gd.Int(slot.error)
    case "store_error":
        return gd.Int(slot.store_error)
    }

    return -1
}

// slot_key returns the browser record key for the save field's slot name:
// 1 to 48 letters, digits, dots, dashes or underscores.
@(private)
slot_key :: proc(s: ^Shell($S, $C, $A, $E, $N)) -> (string, bool) {
    label := save_path(s)

    if len(label) < 1 || len(label) > 48 {
        return "", false
    }

    for c in label {
        if !((c >= 'a' && c <= 'z') ||
               (c >= 'A' && c <= 'Z') ||
               (c >= '0' && c <= '9') ||
               c == '.' ||
               c == '-' ||
               c == '_') {
            return "", false
        }
    }

    return fmt.tprintf("save/%s/%s", profile_hex(s), label), true
}

// slot_busy reports whether a resume launch must wait for the browser slot: a
// resume needs the slot read to finish first. Always false on native builds.
@(private)
slot_busy :: proc(s: ^Shell($S, $C, $A, $E, $N), resume: bool) -> bool {
    when gd.IS_WEB {
        phase := s.slot.phase
        return resume && (phase == .Closed || phase == .Reading || phase == .Writing)
    } else {
        return false
    }
}

// world_hash digests a World's public projection, as a tool that decodes the
// stored slot computes it.
@(private)
world_hash :: proc(frame: r.Frame($S)) -> u64 {
    codec: sc.Schema
    defer sc.destroy(&codec)
    options := sc.DEFAULT_OPTIONS
    options.projection = .Public

    if sc.init(&codec, S, options).error != .None {
        return 0
    }

    bytes := make([]u8, codec.wire_size, context.temp_allocator)

    if sc.encode(&codec, frame.state, bytes).error != .None {
        return 0
    }

    return sc.digest(bytes) & 0x7fff_ffff_ffff_ffff
}

// slot_frame opens the slot the save field names once the profile is ready,
// reopens it when the field changes in the lobby, and reports each completed
// write in the save notice and in saved_tick and saved_hash.
@(private)
slot_frame :: proc(s: ^Shell($S, $C, $A, $E, $N), session: ^rgd.Session(S, C, A, E, N), running: bool) {
    when gd.IS_WEB {
        if !profile_available(s) || (running && session.role != .Solo) {
            return
        }

        slot := &s.slot
        key, valid := slot_key(s)

        if !valid {
            if !running && slot.phase != .Writing {
                rgd.browser_checkpoint_close(slot)
            }

            return
        }

        if slot.phase == .Closed || (!running && slot.phase != .Writing && key != slot.key) {
            rgd.browser_checkpoint_close(slot)
            s.receipt_seen = 0
            rgd.browser_checkpoint_open(slot, storage_name(s.config), key, s.model, s.config.content, s.token)
        }

        rgd.browser_checkpoint_frame(slot)

        if slot.receipt_serial == s.receipt_seen {
            return
        }

        s.receipt_seen = slot.receipt_serial

        if slot.last_success {
            s.saved_tick = slot.saved_tick
            s.saved_hash = world_hash(slot.checkpoint.frame)
            gd.set_string(s.ui.save_notice, "text", fmt.ctprintf("Saved match at tick %d", slot.saved_tick))
            gd.print_str(
                fmt.tprintf(
                    "%s_BROWSER_SAVED tick=%d hash=%d revision=%d",
                    s.config.env,
                    s.saved_tick,
                    s.saved_hash,
                    slot.revision,
                ),
            )
        } else {
            gd.set_string(
                s.ui.save_notice,
                "text",
                slot.store_error == .Conflict ? "Another tab changed this slot. Reload before saving again." : "Could not save. The previous slot was kept.",
            )
            gd.print_str(
                fmt.tprintf("%s_BROWSER_SAVE_REJECTED store=%v error=%v", s.config.env, slot.store_error, slot.error),
            )
        }
    }
}

// slot_status turns the native file row into the browser slot row on web: it
// relabels the save field, offers Resume solo while the slot holds a save,
// keeps Leave disabled while a write is pending and explains the slot's state
// in the lobby notice. A party Room's own save controls take precedence.
@(private)
slot_status :: proc(
    s: ^Shell($S, $C, $A, $E, $N),
    session: ^rgd.Session(S, C, A, E, N),
    room: ^rgd.Room(S, C, A, E, N),
    running: bool,
) {
    when gd.IS_WEB {
        if s.party_enabled && room.ready {
            return
        }

        u := &s.ui
        slot := &s.slot

        if !s.party_enabled {
            if !running {
                gd.set_string(u.status, "text", "Start solo or resume a saved match.")
            }

            gd.canvas_item_set_visible(u.address_row, false)
            gd.line_edit_set_max_length(u.save_path, 48)
            gd.set_string(u.saved_label, "text", "SAVE SLOT")
            gd.canvas_item_set_visible(u.saved_row, !running)
            gd.canvas_item_set_visible(u.resume_row, !running)
            gd.canvas_item_set_visible(u.resume[1], false)
            gd.base_button_set_disabled(
                u.resume[0],
                running || !profile_available(s) || slot.phase != .Ready || !slot.has_checkpoint,
            )
        }

        solo := running && session.role == .Solo
        can_save := solo && session.ready
        gd.base_button_set_disabled(u.leave, running && slot.phase == .Writing)
        gd.canvas_item_set_visible(u.save, can_save)
        gd.canvas_item_set_visible(u.save_notice, solo)
        gd.base_button_set_disabled(u.save, !can_save || slot.phase != .Ready || session.fenced)

        if s.party_enabled {
            return
        }

        for button, entry in u.entries {
            if entry != .Solo {
                gd.canvas_item_set_visible(button, false)
            }
        }

        if running || !profile_available(s) {
            return
        }

        if _, valid := slot_key(s); !valid {
            notice(s, "Use 1–48 letters, numbers, dots, dashes or underscores for the slot.")
        } else if slot.phase == .Reading {
            s.slot_loading = true
            notice(s, "Loading the saved slot…")
        } else if slot.phase == .Ready && s.slot_loading {
            s.slot_loading = false
            notice(
                s,
                slot.has_checkpoint ? "Saved slot ready. Resume whenever you like." : "No saved match in this slot. Start a new solo match.",
            )
        } else if slot.phase == .Failed {
            notice(s, "This saved slot could not be read. Choose another slot or reload.")
        }
    }
}
