package replay_duel

import "core:fmt"
import "core:strings"
import gd "godot:godot"
import "godot:launch"
import authority "godot:replay/authority"
import provision "godot:replay/provision"
import rgd "godot:replay/godot"
import game "../shared/duel"

duel_direct_options :: proc(self: ^ReplayDuel) -> (rgd.P2P_Direct_Options, bool) {
    address := launch.setting(DUEL_ENV, "bind_address")
    port := launch.setting_int(DUEL_ENV, "bind_port", 0)

    if address == "" && port == 0 {
        return {}, true
    }

    if address == "" {
        address = self.address
    }

    if port == 0 {
        port = int(self.port)
    }

    if port < 1 || port > 65535 {
        return {}, false
    }

    endpoint, valid := authority.endpoint(address, u16(port))
    return {listen = endpoint}, valid
}

duel_online_ready :: proc(self: ^ReplayDuel) -> bool {
    mode := launch.setting(DUEL_ENV, "party")

    if mode == "" {
        return false
    }

    self.online_enabled = true

    if (mode != "create" && mode != "join" && mode != "rejoin") || self.spectator || self.watch_enabled {
        duel_fail(self, "invalid participant enrollment mode")
        return true
    }

    local := launch.setting_int(DUEL_ENV, "local", 0) == 1
    storage, storage_ok := duel_online_storage_open(self, local)

    if !storage_ok {
        duel_fail(self, "native enrollment storage")
        return true
    }

    endpoint, _ := authority.endpoint("rtc", 1)

    when !gd.IS_WEB {
        if self.archive_path == "" {
            self.archive_path = strings.clone("user://duel-participant.rply")
        }

        valid: bool
        endpoint, valid = authority.endpoint(self.address, self.port)

        if !valid {
            duel_fail(self, "native endpoint")
            return true
        }
    }

    cfg := rgd.Party_Config {
        service           = launch.setting(DUEL_ENV, "service"),
        namespace         = "replay-duel-rooms",
        content           = game.CONTENT,
        endpoint          = endpoint,
        invite_role       = .Player,
        invite_uses       = 1,
        local_development = local,
        storage           = storage,
        tls               = self.online_tls,
        ice_json          = launch.setting(DUEL_ENV, "ice"),
    }

    if !rgd.p2p_party_open(&self.online, cfg, 2) {
        duel_fail(self, "party enrollment configuration")
        return true
    }

    gd.set_text(self.status, "Opening match enrollment…")
    return true
}

duel_online_frame :: proc(self: ^ReplayDuel) {
    o := &self.online
    rgd.p2p_party_frame(o)

    if o.failed {
        // Established P2P gameplay does not require a live enrollment service.
        // A future process/rejoin must register again; retained RTC credentials
        // remain scoped and the signaling provider still checks revocation.
        if !self.online_launched {
            duel_fail(self, rgd.p2p_party_message(o))
        }

        return
    }

    if !o.started && o.party.recent_loaded {
        mode := launch.setting(DUEL_ENV, "party")
        ticket: provision.Ticket

        if mode == "join" {
            valid: bool
            ticket, valid = provision.ticket_parse(launch.setting(DUEL_ENV, "invite"))

            if !valid {
                duel_fail(self, "invalid match invite")
                return
            }
        }

        if !rgd.p2p_party_begin(o, mode == "create" ? .Create : mode == "join" ? .Join : .Rejoin, ticket) {
            duel_fail(self, "match enrollment could not begin")
            return
        }
    }

    if !self.online_launched {
        gd.set_text(self.status, rgd.p2p_party_message(o))

        if o.party.invited {
            gd.set_text(self.room_label, "Invitation ready — use Copy join link to invite the other player.")
        }

        if !o.ready {
            return
        }

        self.admission = o.authorization
        self.authenticated = true
        self.listening = self.admission.identity.member == self.admission.match.members[0]
        self.online_launched = true
        self.started = gd.time_get_ticks_msec(gd.singleton_time())
        gd.print(
            fmt.tprintf(
                "RDP_PROVISIONED session=%d member=%d incarnation=%d",
                self.admission.match.session,
                self.admission.identity.member,
                self.admission.identity.incarnation,
            ),
        )
        duel_start(self)
    }
}

@(gd_method)
replay_duel_party_invite :: proc(self: ^ReplayDuel) -> string {
    return self.online_enabled && self.online.party.invited ? string(self.online.party.code[:]) : ""
}
