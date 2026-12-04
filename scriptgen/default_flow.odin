package scriptgen

// The default session flow: the lobby handlers a simple game does not write.
//
// A class with the standard stack (one direct kboot.Boot, ksess.Session and
// kcomms.Comms, plus a ksim.Lane for a simulation game) gets, for each name it
// leaves unwritten:
//
//   <game>_on_host   host from the menu, then start at once when
//                    Options.min_players is 1 (kboot.boot_default_host)
//   <game>_on_join   join by code or by address (kboot.boot_default_join)
//   <game>_on_start  once, on the authority: spawn every player seat's avatar,
//                    then start replicating
//   <game>_on_chat   send chat outside the menu (kboot.boot_default_chat)
//
// plus `<game>_spawn_avatar(self, seat)` when exactly one entity kind is
// tagged `avatar`, a late-join handler that spawns an avatar for a player
// who joins mid-game unless the game declares `<game>_player_joined_then`,
// and a `roster` method that returns the session's roster as Godot data
// (kboot.boot_roster) for a GDScript listener.
// When both on_host and on_join are generated, the generated attach starts the
// `role` launch setting (solo, host, join, watch, serve). Hand-written always
// wins, name by name. Replacing a lobby handler is what most games do, so it
// is not announced; a hand-written spawn procedure is, like any other
// generated helper that yields.
//
// The avatar procedures `<kind>_seated` and `<kind>_variant` are paired in
// resolve_entities; this pass decides whether a generated spawn calls them. An
// `onready=PATH,spawn_points` field makes the generated spawn start each avatar
// at its seat's spawn point (position.odin, kboot.boot_spawn_point).

import "core:fmt"
import "core:strings"
import decl "godot:decl"

DEFAULT_FLOW_HANDLERS :: [4]string{"on_host", "on_join", "on_start", "on_chat"}

// One lobby handler's verdict: generated, or the hand-written method to call.
@(private = "file")
Flow_Handler :: struct {
    generate: bool,
    call:     string, // the proc the generated flow calls for this handler
    args:     int, // the hand-written method's argument count (generated: the standard count)
    loc:      Loc, // the hand-written proc's location (diagnostics)
}

@(private = "file")
flow_handler :: proc(s: ^Script, procs: map[string]Proc_Site, snake, name: string) -> Flow_Handler {
    standard := fmt.tprintf("%s_%s", snake, name)

    for m in s.methods {
        if m.gd_name != name {
            continue
        }

        site := procs[m.proc_name] // hand-written wins
        return {call = m.proc_name, args = len(m.args), loc = site.loc}
    }

    if site, exists := procs[standard]; exists {
        error_at(
            site.loc,
            "%s is the default session flow's %s handler, but it is not marked @(gd_method), so the lobby cannot call it and scriptgen cannot generate the default in its place. Mark it @(gd_method), or rename it.",
            standard,
            name,
        )
        return {call = standard, loc = site.loc}
    }

    return {generate = true, call = standard}
}

resolve_default_flow :: proc(s: ^Script, procs: map[string]Proc_Site) {
    s.flow_avatar = -1
    snake := decl.snake_name(s.struct_name)

    if !s.kit_stack {
        if s.spawn_points.field != "" {
            error_at(
                s.spawn_points.loc,
                "%s.%s: `spawn_points` places the avatars of the default session flow, which only a class with the standard stack gets: one direct kboot.Boot, ksess.Session and kcomms.Comms field (plus one ksim.Lane for a simulation game) on %s. Add them, or remove `spawn_points` and place avatars where your own code spawns them (kboot.boot_spawn_point)",
                s.struct_name,
                s.spawn_points.field,
                s.struct_name,
            )
        }

        // No standard stack, no default flow, so nothing would ever call a
        // declared avatar procedure.
        for e in s.entities {
            for hook in ([2]string{e.seated, e.variant_hook}) {
                if hook == "" {
                    continue
                }

                error_at(
                    procs[hook].loc,
                    "%s is called by the default session flow's avatar spawn, which only a class with the standard stack gets: one direct kboot.Boot, ksess.Session and kcomms.Comms field (plus one ksim.Lane for a simulation game) on %s. Add them, or set the avatar's fields where your own code spawns it and remove %s.",
                    hook,
                    s.struct_name,
                    hook,
                )
            }
        }

        return
    }

    host := flow_handler(s, procs, snake, "on_host")
    join := flow_handler(s, procs, snake, "on_join")
    start := flow_handler(s, procs, snake, "on_start")
    chat := flow_handler(s, procs, snake, "on_chat")
    s.flow_host, s.flow_join, s.flow_start, s.flow_chat = host.generate, join.generate, start.generate, chat.generate
    s.flow_host_call, s.flow_join_call, s.flow_start_call = host.call, join.call, start.call

    // Both connection handlers generated: the attach may start them itself.
    s.flow_role = s.flow_host && s.flow_join && s.net_attach

    // The default host and the `solo` and `serve` roles start the game through
    // on_start, whichever one that is.
    if !start.generate && start.args != 0 && (s.flow_host || s.flow_role) {
        error_at(
            start.loc,
            "%s takes arguments, but the default session flow's on_host starts the game by calling it with none. Give it the shape `proc(self: ^%s)`, or write on_host yourself.",
            start.call,
            s.struct_name,
        )
    }

    // ---- the avatar spawn ----
    late_hand := false
    joined_ev := -1

    for ev, i in SESSION_EVENTS {
        if ev.suffix == "player_joined" {
            joined_ev = i
        }
    }

    for h in s.event_hooks {
        if h.ev == joined_ev && h.then_proc != "" {
            late_hand = true
        }
    }

    avatars := make([dynamic]int, context.temp_allocator)

    for e, i in s.entities {
        if e.avatar {
            append(&avatars, i)
        }
    }

    spawn_name := fmt.tprintf("%s_spawn_avatar", snake)
    _, spawn_hand := procs[spawn_name]
    needs_spawn := s.flow_start || !late_hand

    switch {
    case spawn_hand:
        note_yield("default avatar spawn", spawn_name)
        s.flow_spawn_call = spawn_name
    case len(avatars) == 1:
        s.flow_spawn = true
        s.flow_avatar = avatars[0]
        s.flow_spawn_call = spawn_name
    case len(avatars) > 1 && needs_spawn:
        kinds := make([dynamic]string, context.temp_allocator)

        for i in avatars {
            append(&kinds, s.entities[i].target)
        }

        error_at(
            Loc{s.path, s.entities[avatars[1]].line},
            "%s tags %d entity kinds `avatar` (%s), so the default session flow cannot choose which one a player gets. Write `%s :: proc(self: ^%s, seat: knet.Player_Id)` to spawn the right one; the default start and late join then call yours.",
            s.struct_name,
            len(avatars),
            strings.join(kinds[:], ", ", context.temp_allocator),
            spawn_name,
            s.struct_name,
        )
    }

    // The avatar procedures run only inside the generated spawn.
    for e, i in s.entities {
        if s.flow_spawn && i == s.flow_avatar {
            continue
        }

        reason := fmt.tprintf("%s tags more than one kind `avatar`, so no spawn procedure is generated", s.struct_name)

        if spawn_hand {
            reason = fmt.tprintf("%s writes its own %s", s.struct_name, spawn_name)
        }

        for hook in ([2]string{e.seated, e.variant_hook}) {
            if hook == "" {
                continue
            }

            error_at(
                procs[hook].loc,
                "%s is called only by the generated %s, and %s. Set the avatar's fields where your spawn procedure makes it, and remove %s.",
                hook,
                spawn_name,
                reason,
                hook,
            )
        }
    }

    resolve_spawn_points(s, spawn_name, spawn_hand, len(avatars))

    // ---- late join ----
    if !late_hand && s.flow_spawn_call != "" {
        if !s.flow_start {
            error_at(
                start.loc,
                "%s writes its own on_start (%s), so the default late join would spawn players who join mid-game differently from the ones your start spawns. Declare `@(gd_hook) %s_player_joined_then :: proc(self: ^%s, id: knet.Player_Id, rejoin: bool)` to handle them (call `%s(self, id)` when `kboot.boot_late_joiner(&self.boot, id, rejoin)` to keep the default spawn), or remove %s to use the default start.",
                s.struct_name,
                start.call,
                snake,
                s.struct_name,
                s.flow_spawn_call,
                start.call,
            )
        } else {
            s.flow_late_join = true
            std := fmt.tprintf("_%s_std_player_joined_then", snake)
            paired := false

            for &h in s.event_hooks {
                if h.ev == joined_ev {
                    h.then_proc = std
                    paired = true
                }
            }

            if !paired {
                append(&s.event_hooks, Event_Hook{ev = joined_ev, then_proc = std})
            }
        }
    }

    // ---- the generated handlers' method rows ----
    none := Variant_Info {
        enum_name = ".Nil",
        kind      = .Nil,
    }

    for name, i in DEFAULT_FLOW_HANDLERS {
        generated := [4]bool{s.flow_host, s.flow_join, s.flow_start, s.flow_chat}

        if !generated[i] {
            continue
        }

        m := Method_Info {
            proc_name = fmt.tprintf("%s_%s", snake, name),
            gd_name   = name,
            ret       = none,
        }

        if name == "on_chat" {
            vi, _ := map_variant("gd.String")
            append(&m.args, Arg{name = "text", type_text = "gd.String", vi = vi})
        }

        append(&s.methods, m)
    }

    // ---- the roster, as Godot data for a GDScript listener ----
    for m in s.methods {
        if m.gd_name == ROSTER_METHOD {
            note_yield("roster method", ROSTER_METHOD) // hand-written wins
            return
        }
    }

    array_vi, _ := map_variant("gd.Array")
    s.flow_roster = true
    append(
        &s.methods,
        Method_Info {
            proc_name = fmt.tprintf("_%s_%s", snake, ROSTER_METHOD),
            gd_name = ROSTER_METHOD,
            ret = array_vi,
            ret_type = "gd.Array",
            owned_return = true,
        },
    )
}

// The method a class with the standard stack gets for reading the session's roster
// from GDScript (kboot.boot_roster).
ROSTER_METHOD :: "roster"

// `onready=PATH,spawn_points` places the generated avatar spawn's avatars, so
// it needs that spawn, an avatar kind with a `position` field, and a node of
// the avatar's dimension (Node2D for a 2D avatar, Node3D for a 3D one).
@(private = "file")
resolve_spawn_points :: proc(s: ^Script, spawn_name: string, spawn_hand: bool, avatars: int) {
    sp := s.spawn_points

    if sp.field == "" {
        return
    }

    if spawn_hand {
        error_at(
            sp.loc,
            "%s.%s: `spawn_points` is read only by the generated %s, and %s writes its own. Call `kboot.boot_spawn_point(&self.%s, self.%s, seat)` in your spawn procedure to place the avatar, and remove `spawn_points`",
            s.struct_name,
            sp.field,
            spawn_name,
            s.struct_name,
            s.boot_field,
            sp.field,
        )
        return
    }

    if avatars == 0 {
        error_at(
            sp.loc,
            "%s.%s: `spawn_points` places each player's avatar, but no entity kind on %s is tagged `avatar`. Add `avatar` to the entity tag of the scene players control (`gd:\"entity=Player:1,avatar\"`)",
            s.struct_name,
            sp.field,
            s.struct_name,
        )
        return
    }

    if !s.flow_spawn {
        return // two avatar kinds: already reported with the spawn procedure to write
    }

    e := s.entities[s.flow_avatar]
    link := entity_position(e)

    if e.symbol == nil {
        return
    }

    if link.dims == 0 {
        error_at(
            sp.loc,
            "%s.%s: `spawn_points` sets each avatar's position, but %s declares no position field. Add `position` to the lane tag of the field that holds it, for example `x, y: f32 `gd:\"owner,position\"``",
            s.struct_name,
            sp.field,
            e.target,
        )
        return
    }

    want := link.dims == 2 ? "Node2d" : "Node3d"
    marker := link.dims == 2 ? "Marker2D" : "Marker3D"
    handle := strings.trim_prefix(sp.handle, "gd.")

    if covers, known := class_handle_covers(want, handle); known && !covers {
        error_at(
            sp.loc,
            "%s.%s: `spawn_points` is a %s, but the avatar %s has a %dD position, so its spawn points are %s children of a %s. Write `%s: gd.%s `gd:\"onready=%s,spawn_points\"`` and place %s nodes under it",
            s.struct_name,
            sp.field,
            sp.handle,
            e.target,
            link.dims,
            marker,
            want == "Node2d" ? "Node2D" : "Node3D",
            sp.field,
            want,
            sp.path,
            marker,
        )
    }
}

// Whether the class uses any default lobby handler: the generated attach then
// turns on the default flow's lobby behavior (kboot.boot_default_flow).
flow_in_use :: proc(s: ^Script) -> bool {
    return s.flow_host || s.flow_join || s.flow_start || s.flow_chat
}

// The default flow's procedures: the generated lobby handlers, the avatar
// spawn and the late-join handler. The attach's share (kboot.boot_default_flow
// and the role switch) is emitted with the facade.
emit_default_flow :: proc(b: ^strings.Builder, s: ^Script, cls, snake: string) {
    if s.flow_roster {
        fmt.sbprintf(
            b,
            "// The `roster` method: the session's roster as Godot data, for a GDScript\n" +
            "// listener (kboot.boot_roster). A @(gd_method) %s_roster replaces it.\n" +
            "@(private = \"file\")\n" +
            "_%s_roster :: proc(self: ^%s) -> gd.Array {{\n" +
            "\treturn kboot.boot_roster(&self.%s)\n" +
            "}}\n\n",
            snake,
            snake,
            cls,
            s.boot_field,
        )
    }

    if !flow_in_use(s) && !s.flow_spawn && !s.flow_late_join {
        return
    }

    strings.write_string(b, "// ---- default session flow: the lobby handlers and the avatar spawn ----\n\n")

    if s.flow_host {
        fmt.sbprintf(
            b,
            "// The default Host button: host from the menu (kboot.boot_default_host),\n" +
            "// then start at once when Options.min_players is 1.\n" +
            "// Write %s_on_host to replace it.\n" +
            "%s_on_host :: proc(self: ^%s) {{\n" +
            "\tif kboot.boot_default_host(&self.%s) && self.%s.min_players <= 1 {{\n" +
            "\t\t%s(self)\n" +
            "\t}}\n" +
            "}}\n\n",
            snake,
            snake,
            cls,
            s.boot_field,
            s.boot_field,
            s.flow_start_call,
        )
    }

    if s.flow_join {
        fmt.sbprintf(
            b,
            "// The default Join button: join by code or by address\n" +
            "// (kboot.boot_default_join). Write %s_on_join to replace it.\n" +
            "%s_on_join :: proc(self: ^%s) {{\n" +
            "\tkboot.boot_default_join(&self.%s)\n" +
            "}}\n\n",
            snake,
            snake,
            cls,
            s.boot_field,
        )
    }

    if s.flow_start {
        fmt.sbprintf(
            b,
            "// The default Start button: once, on the authority, spawn an avatar for\n" +
            "// every player seat, then start replicating.\n" +
            "// Write %s_on_start to replace it.\n" +
            "%s_on_start :: proc(self: ^%s) {{\n" +
            "\tif !kboot.boot_can_start(&self.%s) {{return}}\n",
            snake,
            snake,
            cls,
            s.boot_field,
        )

        if s.flow_spawn_call != "" {
            fmt.sbprintf(
                b,
                "\tfor seat in kboot.boot_player_seats(&self.%s) {{\n\t\t%s(self, seat)\n\t}}\n",
                s.boot_field,
                s.flow_spawn_call,
            )
        }

        fmt.sbprintf(b, "\tksess.session_start_replicating(self.%s.ses)\n}}\n\n", s.boot_field)
    }

    if s.flow_chat {
        fmt.sbprintf(
            b,
            "// The default chat box handler (kboot.boot_default_chat).\n" +
            "// Write %s_on_chat to replace it.\n" +
            "%s_on_chat :: proc(self: ^%s, text: gd.String) {{\n" +
            "\tkboot.boot_default_chat(&self.%s, text)\n" +
            "}}\n\n",
            snake,
            snake,
            cls,
            s.boot_field,
        )
    }

    if s.flow_spawn {
        e := s.entities[s.flow_avatar]
        tsnake := entity_helper(e)
        upper := strings.to_upper(tsnake)
        variant := ""
        steps := strings.builder_make(context.temp_allocator)

        if e.variant_hook != "" {
            variant = fmt.tprintf(", ksess.Scene_Variant(%s(self, seat))", e.variant_hook)
            fmt.sbprintf(&steps, "// %s chooses its scene.\n", e.variant_hook)
        }

        if s.spawn_points.field != "" {
            fmt.sbprintf(
                &steps,
                "// It starts at its seat's spawn point under %s (kboot.boot_spawn_point).\n",
                s.spawn_points.field,
            )
        }

        if e.seated != "" {
            fmt.sbprintf(&steps, "// %s sets its spawn fields before the spawn is sent.\n", e.seated)
        }

        fmt.sbprintf(
            b,
            "// Spawn `seat`'s %s avatar unless it has one (kboot.boot_needs_avatar).\n" +
            "%s" +
            "// Authority only; returns whether an avatar was spawned. The default\n" +
            "// start and late join call this; write %s_spawn_avatar to replace it.\n" +
            "%s_spawn_avatar :: proc(self: ^%s, seat: knet.Player_Id) -> bool {{\n" +
            "\tif !kboot.boot_needs_avatar(&self.%s, %s_TYPE, seat) {{return false}}\n" +
            "\t_e, _id := ksess.session_spawn_make(self.%s.ses, %s_TYPE, seat%s)\n" +
            "\tif _e == nil {{return false}}\n",
            e.target,
            strings.to_string(steps),
            snake,
            snake,
            cls,
            s.boot_field,
            upper,
            s.boot_field,
            upper,
            variant,
        )

        if s.spawn_points.field != "" {
            link := entity_position(e)
            want := link.dims == 2 ? "gd.Node2d" : "gd.Node3d"
            points := fmt.tprintf("self.%s", s.spawn_points.field)

            if s.spawn_points.handle != want {
                points = fmt.tprintf("cast(%s)%s", want, points)
            }

            fmt.sbprintf(
                b,
                "\tif _at, _ok := kboot.boot_spawn_point(&self.%s, %s, seat); _ok {{\n" +
                "\t\t_avatar := cast(^%s)_e\n" +
                "\t\t%s\n" +
                "\t}}\n",
                s.boot_field,
                points,
                entity_type(e),
                position_assign(link, "_avatar", "_at"),
            )
        }

        if e.seated != "" {
            fmt.sbprintf(b, "\t%s(self, cast(^%s)_e, seat)\n", e.seated, entity_type(e))
        }

        fmt.sbprintf(b, "\tkboot.boot_spawn_send(&self.%s, _id)\n\treturn true\n}}\n\n", s.boot_field)
    }

    if s.flow_late_join {
        fmt.sbprintf(
            b,
            "// The default late join: a player who joins after the game started gets an\n" +
            "// avatar. Declare %s_player_joined_then to replace it.\n" +
            "@(private = \"file\")\n" +
            "_%s_std_player_joined_then :: proc(self: ^%s, id: knet.Player_Id, rejoin: bool) {{\n" +
            "\tif kboot.boot_late_joiner(&self.%s, id, rejoin) {{\n" +
            "\t\t%s(self, id)\n" +
            "\t}}\n" +
            "}}\n\n",
            snake,
            snake,
            cls,
            s.boot_field,
            s.flow_spawn_call,
        )
    }
}

// The generated attach's share of the default flow: the lobby behavior, then
// the `role` launch setting when both connection handlers are the defaults.
emit_default_flow_attach :: proc(b: ^strings.Builder, s: ^Script) {
    if !flow_in_use(s) {
        return
    }

    fmt.sbprintf(b, "\tkboot.boot_default_flow(&self.%s)\n", s.boot_field)

    if !s.flow_role {
        return
    }

    fmt.sbprintf(
        b,
        "\tswitch kboot.boot_role(&self.%s) {{\n" +
        "\tcase .Lobby:\n" +
        "\tcase .Solo:\n\t\tif kboot.boot_default_solo(&self.%s) {{\n\t\t\t%s(self)\n\t\t}}\n" +
        "\tcase .Host:\n\t\t%s(self)\n" +
        "\tcase .Join:\n\t\t%s(self)\n" +
        "\tcase .Watch:\n\t\tkboot.boot_default_watch(&self.%s)\n" +
        "\tcase .Serve:\n\t\tif kboot.boot_default_serve(&self.%s) {{\n\t\t\t%s(self)\n\t\t}}\n" +
        "\t}}\n",
        s.boot_field,
        s.boot_field,
        s.flow_start_call,
        s.flow_host_call,
        s.flow_join_call,
        s.boot_field,
        s.boot_field,
        s.flow_start_call,
    )
}
