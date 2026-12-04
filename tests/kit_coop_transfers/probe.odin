package cavecrawl_scripts

import gd "godot:godot"
import knet "godot:kit/net"
import ksess "godot:kit/session"
import netgd "godot:kit/netgd"
import items "godot:kit/items"
import interact "godot:kit/interact"

@(gd_method)
cave_lobby_transfer_setup :: proc(g: ^CaveLobby, down: bool) {
    if !g.ses.is_host {
        return
    }

    if down {
        // Set up the downed episode without a projectile, spill or bleed-out timer.
        g.me_spel.hp = 0
        g.me_spel.rescue_revision += 1
        return
    }

    for _, sp in g.spelunkers {
        if sp != g.me_spel {
            _ = items.add(&g.table, sp.bag[:], GEM, 3)
        }
    }
}

@(gd_method)
cave_lobby_transfer_read :: proc(g: ^CaveLobby, key: string) -> gd.Int {
    switch key {
    case "host_hp", "host_bag", "down":
        sp, found := spelunker_owned_by(&g.boot, 1)

        if !found {
            return -1
        }

        if key == "host_hp" {
            return gd.Int(sp.hp)
        }

        if key == "host_bag" {
            return gd.Int(items.count_of(sp.bag[:], GEM))
        }

        return gd.Int(sp.rescue_revision)
    case "till":
        for _, chest in g.chests {
            return gd.Int(chest.till)
        }
    case "chest":
        for _, chest in g.chests {
            return gd.Int(chest.revision)
        }
    case "seat":
        return gd.Int(g.ses.me)
    }

    return -1
}

@(gd_method)
cave_lobby_transfer_issue :: proc(g: ^CaveLobby, revive: bool, revision: gd.Int) -> gd.Int {
    outcome: knet.Action_Outcome

    if revive {
        sp, found := spelunker_owned_by(&g.boot, 1)

        if !found {
            return 0
        }

        sample, ok := spelunker_revive_capture(&g.boot, sp)

        if !ok {
            return 0
        }

        sample.revision = u32(revision)
        outcome = spelunker_revive_cmd(&g.boot, sp, &sample)
    } else {
        for _, chest in g.chests {
            sample, ok := chest_take_capture(&g.boot, chest)

            if !ok {
                return 0
            }

            sample.revision = u32(revision)
            outcome = chest_take_cmd(&g.boot, chest, 0, &sample)
            break
        }
    }

    return gd.Int(outcome.seq)
}


// All setup/restore stays inside one callback before the measured match.
// Validate the same generated commands on the authority without sending setup state.
@(gd_method)
cave_lobby_transfer_boundaries :: proc(g: ^CaveLobby) -> bool {
    target, found := spelunker_owned_by(&g.boot, 2)
    actor := g.me_spel

    if !g.ses.is_host || !found || actor == nil || g.level.revive_price != 3 {
        return false
    }

    if !interact.in_range({actor.x, actor.y, 0}, {target.x, target.y, 0}, REACH) {
        return false
    }

    actor_start, target_start, hp_start := actor.bag, target.bag, target.hp

    defer {
        actor.bag, target.bag, target.hp = actor_start, target_start, hp_start
    }

    target.bag, target.hp = {}, 0
    actor.bag[0] = {GEM, 2}
    short := spelunker_revive_cmd(&g.boot, target)

    if short.reason != .Predicate ||
       actor.bag[0].count != 2 ||
       target.hp != 0 ||
       items.count_of(target.bag[:], GEM) != 0 {
        return false
    }

    actor.bag[0] = {GEM, 3}

    for &slot in target.bag {
        slot = {TORCH, 5}
    }

    full := spelunker_revive_cmd(&g.boot, target)

    if full.reason != .Predicate ||
       actor.bag[0].count != 3 ||
       target.hp != 0 ||
       items.count_of(target.bag[:], TORCH) != 5 * len(target.bag) {
        return false
    }

    actor.bag = target.bag

    for _, chest in g.chests {
        if !interact.in_range({actor.x, actor.y, 0}, {chest.x, chest.y, 0}, REACH) {
            return false
        }

        revision, slots := chest.revision, chest.slots
        // A held observation is bound to its verb. A saturated managed
        // revision refuses before gameplay even when the buyer has capacity.
        sample, sampled := chest_take_capture(&g.boot, chest)

        if !sampled || chest_buy_cmd(&g.boot, chest, 1, &sample).reason != .Stale {
            return false
        }

        actor.bag = {}
        chest.revision = max(u32)
        exhausted := chest_take_cmd(&g.boot, chest, 0)
        chest.revision = revision

        if exhausted.reason != .Predicate || chest.slots != slots || items.count_of(actor.bag[:], GEM) != 0 {
            return false
        }

        actor.bag = target.bag
        receipt := chest_buy_request(&g.boot, chest, 1)
        verdict, ready := ksess.session_action_poll(&g.ses, receipt)

        if !ready || verdict.state != .Rejected || verdict.reason != .Predicate || chest.revision != revision {
            return false
        }

        denied := chest_take_cmd(&g.boot, chest, 0)
        return(
            denied.reason == .Predicate &&
            chest.slots == slots &&
            chest.revision == revision &&
            actor.bag == target.bag \
        )
    }

    return false
}

@(gd_method)
cave_lobby_send_after_retirement :: proc(g: ^CaveLobby, peer: gd.Int) -> gd.Int {
    payload := [1]u8{0}
    return gd.Int(netgd.send_reliable(g.owner, int(peer), payload[:]))
}

// A broadcast while a retired endpoint is still listed reaches the live peers
// only. The frame byte is not the session's, so those peers drop it unread.
@(gd_method)
cave_lobby_broadcast_after_retirement :: proc(g: ^CaveLobby) -> gd.Int {
    payload := [1]u8{0x7f}
    return gd.Int(netgd.send_reliable(g.owner, 0, payload[:]))
}


@(gd_method)
cave_lobby_buy_torch :: proc(g: ^CaveLobby) -> gd.Int {
    for _, chest in g.chests {
        return gd.Int(cave_purchase(g, chest, 1))
    }

    return 0
}
