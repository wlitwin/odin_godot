//gd:extends Node2D
//gd:class ReplayNetwork
package replay_hello

import "core:fmt"
import "core:crypto/sha2"
import gd "godot:godot"
import "godot:gdext"
import "godot:launch"
import r "godot:replay"
import net "godot:replay/net"
import tr "godot:replay/transport"
import d "godot:replay/definitions"
import v "godot:replay/view"
import game "../shared/hello"
import rgd "godot:replay/godot"
import scenegd "godot:replay/godot/scene"
import inputgd "godot:replay/godot/input"
import transportgd "godot:replay/godot/transport"

// The prefix of this example's launch settings: REPLAY_PORT, else --port.
HELLO_ENV :: "REPLAY"

ReplayNetwork :: struct {
    owner:                                         gd.Node2d,
    // The Session group (Role, Port, Address), stored as session_role,
    // session_port and session_address: what the scene plays when the
    // matching launch setting is unset.
    settings:                                      rgd.Settings `gd:"prefix=session"`,
    status:                                        gd.Label `gd:"onready=Status"`,
    effect:                                        gd.Node2d `gd:"onready=Flash"`,
    walls:                                         gd.Node2d `gd:"onready=Walls"`, // the arena, instanced from walls.tscn
    clock:                                         r.Clock,
    buttons:                                       r.Buttons,
    enet:                                          transportgd.Enet,
    delay:                                         tr.Delay,
    wire:                                          tr.Transport,
    server:                                        game.Server,
    client:                                        game.Client,
    views:                                         scenegd.Nodes2,
    hosting, spectating, dedicated, ready, failed: bool,
    begins, cancels, applied, rejected:            u32,
    flash:                                         f64,
}

replay_network_ready :: proc(self: ^ReplayNetwork) {
    // The role, port and address: REPLAY_ROLE, REPLAY_PORT and
    // REPLAY_ADDRESS, else --role, --port and --address on the command line,
    // else the Session group in the Inspector (network.tscn hosts on 49421).
    options, problem := rgd.settings_options(&self.settings, HELLO_ENV)

    if problem != "" {
        replay_network_fail(self, problem)
        return
    }

    // The arena comes from the scene (level.odin). Its walls are the World's
    // content identity, so a peer whose arena differs is refused.
    level, report := hello_level(self.walls)

    if report.error != .None {
        replay_network_fail(self, fmt.tprintf("level %s: %s", d.report_path(&report), d.report_message(&report)))
        return
    }

    switch options.role {
    case .Host:
        self.hosting = true
    case .Server:
        self.hosting, self.dedicated = true, true
    case .Client:
    case .Observer:
        self.spectating = true
    case .Solo:
        replay_network_fail(self, "the Network scene plays host, serve, join or watch, not solo")
        return
    }

    latency := launch.setting_int(HELLO_ENV, "latency", 0)
    jitter := launch.setting_int(HELLO_ENV, "jitter", 0)
    loss := launch.setting_int(HELLO_ENV, "loss", 0)
    duplicate := launch.setting_int(HELLO_ENV, "duplicate", 0)

    if latency < 0 ||
       latency > 10000 ||
       jitter < 0 ||
       jitter > 10000 ||
       loss < 0 ||
       loss > 10000 ||
       duplicate < 0 ||
       duplicate > 10000 {
        replay_network_fail(self, "configuration")
        return
    }

    ok := false

    if self.hosting {
        ok = transportgd.enet_host(&self.enet, options.port, 16)
    } else {
        ok = transportgd.enet_join(&self.enet, options.address, options.port)
    }

    if !ok {
        replay_network_fail(self, "transport")
        return
    }

    self.wire = transportgd.enet_transport(&self.enet)

    if latency > 0 || jitter > 0 || loss > 0 || duplicate > 0 {
        ok = tr.delay_init(&self.delay, self.wire, u32(latency))

        if !ok {
            replay_network_fail(self, "delay")
            return
        }

        tr.delay_faults(&self.delay, u32(jitter), u32(loss), u32(duplicate), 42)
        self.wire = tr.delay_transport(&self.delay)
    }

    cfg := net.DEFAULT_CONFIG
    cfg.content = game.content({level = level})
    err: net.Error

    if self.hosting {
        // The arena starts empty; each player's actor arrives with its join.
        err = net.server_init(
            &self.server,
            r.Frame(game.World){state = {level = level}},
            game.model(),
            self.wire,
            cfg,
            host_seat = self.dedicated ? r.NO_SEAT : 0,
        )
    } else {
        token := replay_network_token()
        err = net.client_init(&self.client, game.model(), self.wire, token, spectator = self.spectating, cfg = cfg)
    }

    if err != .None {
        replay_network_fail(self, fmt.tprintf("initialization %v", err))
        return
    }

    if !scenegd.nodes_load(&self.views, self.owner, "res://actor.tscn", game.CAPACITY) {
        replay_network_fail(self, "views")
        return
    }

    r.clock_init(&self.clock, cfg.hz)
    self.ready = true

    if self.hosting {
        gd.print("REPLAY_NETWORK_HOST_READY")
    }
}

// Deterministic labels are only for repeatable tests. Normal launches use a
// fresh cryptographic token. The token is not saved, so a relaunched
// application joins with a new identity.
replay_network_token :: proc() -> net.Token {
    if label := launch.setting(HELLO_ENV, "token"); label != "" {
        ctx: sha2.Context_256
        sha2.init_256(&ctx)
        sha2.update(&ctx, transmute([]u8)label)
        digest: [32]u8
        sha2.final(&ctx, digest[:])
        token: net.Token
        copy(token[:], digest[:16])
        return token
    }

    crypto := gd.new_crypto()
    gd.ref_counted_init_ref(crypto)
    bytes := gd.crypto_generate_random_bytes(crypto, 16)
    token: net.Token
    copy(token[:], gd.packed_byte_array_view(&bytes))
    gd.free_packed_byte_array(bytes)

    if gd.ref_counted_unreference(crypto) {
        gdext.object_destroy(crypto)
    }

    return token
}

replay_network_process :: proc(self: ^ReplayNetwork, dt: f64) {
    if !self.ready || self.failed {
        return
    }

    now := u64(gd.time_get_ticks_msec(gd.singleton_time()))

    if self.delay.packets != nil {
        tr.delay_time(&self.delay, now)
    }

    err := self.hosting ? net.server_pump(&self.server, now) : net.client_pump(&self.client, now)

    if err != .None && err != .Presentation {
        replay_network_fail(self, fmt.tprintf("pump %v", err))
        return
    }

    inputgd.sample_button(&self.buttons, "ui_accept")

    if self.buttons.pressed & 1 != 0 {
        if self.hosting && !self.dedicated {
            _, err = net.server_issue(&self.server, game.Action{fire = true})
        }

        if !self.hosting && !self.spectating && self.client.phase == .Running {
            _, err = net.client_issue(&self.client, game.Action{fire = true})
        }

        if err == .None {
            r.buttons_consume(&self.buttons)
        }
    }

    scale := self.hosting ? f64(1) : self.client.clock_scale
    steps, _ := r.clock_add(&self.clock, dt * scale)

    for _ in 0 ..< steps {
        control := game.Control {
            move = inputgd.sample_move("ui_left", "ui_right", "ui_up", "ui_down"),
        }

        if self.hosting {
            if !self.dedicated {
                net.server_local(&self.server, control)
            }

            err = net.server_step(&self.server)

            if err != .None {
                replay_network_fail(self, "server step")
                return
            }

            events: [net.WIRE_EVENTS]r.Occurrence(game.Net_Event)
            n, _ := r.copy_events(&self.server.timeline, self.server.timeline.head, events[:])

            for event in events[:n] {
                if event.value.kind == .Gameplay {
                    replay_network_effect(self, event.value.value)
                }
            }
        } else if !self.spectating && self.client.phase == .Running {
            err = net.client_step(&self.client, control)

            if err != .None && err != .Capacity && err != .Presentation {
                replay_network_fail(self, "client step")
                return
            }
        }

        r.clock_consume(&self.clock)
    }

    if !self.hosting {
        changes: [128]v.Change(game.Net_Event)

        for {
            n := v.drain(&self.client.journal, changes[:])

            if n == 0 {
                break
            }

            for change in changes[:n] {
                if change.occurrence.value.kind != .Gameplay {
                    continue
                }

                switch change.kind {
                case .Begin:
                    replay_network_effect(self, change.occurrence.value.value)
                case .Cancel:
                    self.cancels += 1
                case .Update, .Confirm:
                }
            }
        }

        outcomes: [16]net.Action_Outcome
        n := net.client_outcomes(&self.client, outcomes[:])

        for outcome in outcomes[:n] {
            if outcome.applied {
                self.applied += 1
            } else {
                self.rejected += 1
            }
        }
    }

    self.flash = max(self.flash - dt, 0)
    gd.canvas_item_set_visible(self.effect, self.flash > 0)
    replay_network_paint(self)
}

replay_network_effect :: proc(self: ^ReplayNetwork, event: game.Event) {
    self.begins += 1
    self.flash = 0.12
    gd.node2d_set_position(self.effect, event.position)
}

replay_network_frame :: proc(self: ^ReplayNetwork) -> r.Frame(game.World) {
    if self.hosting {
        frame, _ := r.current(&self.server.timeline)
        return frame
    }

    frame, _ := r.current(&self.client.timeline)
    return frame
}

replay_network_paint :: proc(self: ^ReplayNetwork) {
    frame := replay_network_frame(self)

    // This scene drives the raw network runner. A participant predicts the whole
    // board; a spectator draws all live actor slots on one received bracket.
    if self.spectating {
        a, b, alpha, ready := net.client_present(&self.client)

        if !ready {
            return
        }

        frame = alpha >= 1 ? b : a

        cursor: r.Pool_Cursor

        for actor, id in r.pool_each(&frame.state.actors, &cursor) {
            from, in_a := r.pool_get(&a.state.actors, id)
            to, in_b := r.pool_get(&b.state.actors, id)

            if in_a && in_b {
                actor.body.position = from.body.position + (to.body.position - from.body.position) * alpha
            }
        }
    }

    instances: [game.CAPACITY]scenegd.Instance2
    n := 0

    cursor: r.Pool_Cursor

    for actor, id in r.pool_each(frame.state.actors, &cursor) {
        instances[n] = {
            key = u64(id.generation) << 32 | u64(id.index + 1),
            pose = {position = actor.body.position},
            scale = actor.body.half_size / 8,
            color = actor.owner == 0 ? gd.Color{0.35, 0.85, 1, 1} : gd.Color{1, 0.62, 0.3, 1},
        }
        n += 1
    }

    assert(scenegd.nodes_present(&self.views, instances[:n]))
    role := self.hosting ? "authority" : self.spectating ? "observer" : "predicted player"
    gd.set_text(
        self.status,
        fmt.tprintf(
            "REPLAY / NETWORK    %s    tick %d\nArrows move   Space fires\nShots %d   effects %d   accepted %d",
            role,
            frame.tick,
            frame.state.shots,
            self.begins,
            self.applied,
        ),
    )
}

replay_network_fail :: proc(self: ^ReplayNetwork, message: string) {
    self.failed = true
    gd.print(fmt.tprintf("REPLAY_NETWORK_FAIL %s", message))
}

replay_network_exit_tree :: proc(self: ^ReplayNetwork) {
    net.server_destroy(&self.server)
    net.client_destroy(&self.client)
    scenegd.nodes_destroy(&self.views)
    tr.close(&self.wire)
}
