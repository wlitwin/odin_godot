//gd:extends Node
//gd:class ReplayDuelService
package replay_duel_service

import "core:fmt"
import gd "godot:godot"
import "godot:gdext"
import authority "godot:replay/authority"
import p2p_provision "godot:replay/p2p/provision"
import p2p_provision_sqlite "godot:replay/p2p/provision/sqlite"
import rgd "godot:replay/godot"
import transport "godot:replay/transport"
import game "godot:examples/replay_duel/shared/duel"
import transportgd "godot:replay/godot/transport"

ReplayDuelService :: struct {
    owner:     gd.Node,
    ready:     bool,
    tls:       gd.Tls_Options,
    store:     p2p_provision_sqlite.Store,
    socket:    transportgd.Websocket,
    wire:      transport.Transport,
    rooms:     p2p_provision.Hub,
    pairs:     p2p_provision.Pair_Service,
    signaling: rgd.P2P_Rendezvous_Hub,
}

replay_duel_service_ready :: proc(self: ^ReplayDuelService) {
    port := gd.env_int("DUEL_SERVICE_PORT", 9081)
    local := gd.env_int("DUEL_SERVICE_LOCAL", 0) == 1
    // The default listens on both loopback addresses (127.0.0.1 alone on a host without
    // IPv6 loopback), so games that dial `localhost` connect whichever address their
    // resolver returns.
    address := gd.env_string("DUEL_SERVICE_BIND", transportgd.WEBSOCKET_LOOPBACK)
    loopback := address == transportgd.WEBSOCKET_LOOPBACK || address == "127.0.0.1" || address == "::1"

    if port < 1 || port > 65535 || (local && !loopback) {
        fail(self, "invalid bind configuration")
        return
    }

    if !local {
        certificate := gd.new_x509_certificate()
        gd.ref_counted_init_ref(certificate)
        defer unref(certificate)
        key := gd.new_crypto_key()
        gd.ref_counted_init_ref(key)
        defer unref(key)
        cert_path := gd.new_string_odin(gd.env_string("DUEL_SERVICE_CERT", ""))
        defer gd.free_string(cert_path)
        key_path := gd.new_string_odin(gd.env_string("DUEL_SERVICE_KEY", ""))
        defer gd.free_string(key_path)

        if gd.x509_certificate_load(certificate, cert_path) != .Ok || gd.crypto_key_load(key, key_path, false) != .Ok {
            fail(self, "TLS certificate/key")
            return
        }

        self.tls = gd.tls_options_server(key, certificate)

        if self.tls == nil {
            fail(self, "TLS options")
            return
        }
    }

    path := gd.env_string("DUEL_SERVICE_DB", "")

    if p2p_provision_sqlite.open(&self.store, path, gd.env_int("DUEL_SERVICE_CREATE", 0) == 1) != .None {
        fail(self, "private room database")
        return
    }

    existing: [p2p_provision.MAX_ROOMS]p2p_provision.Bundle
    count, error := p2p_provision_sqlite.load_all(&self.store, game.CONTENT, existing[:])

    if error != .None {
        fail(self, "room inventory")
        return
    }

    socket_cfg := transportgd.DEFAULT_WEBSOCKET_CONFIG
    socket_cfg.peers = 128

    if !transportgd.websocket_host(&self.socket, u16(port), bind_ip = address, cfg = socket_cfg, tls = self.tls) {
        fail(self, fmt.tprintf("listen failed on %s port %d", address, port))
        return
    }

    self.wire = transportgd.websocket_transport(&self.socket)
    cfg := p2p_provision.HUB_CONFIG
    cfg.content, cfg.players, cfg.rooms = game.CONTENT, 2, p2p_provision.MAX_ROOMS

    if p2p_provision.hub_open(
           &self.rooms,
           cfg,
           existing[:count],
           p2p_provision_sqlite.commit,
           &self.store,
           authority.native_clock(),
           self.wire,
       ) !=
       .None {
        fail(self, "room service")
        return
    }

    if !p2p_provision.pair_service_open(&self.pairs, &self.rooms) {
        fail(self, "pair service")
        return
    }

    if !rgd.p2p_rendezvous_hub_init(&self.signaling, &self.rooms, &self.socket) {
        fail(self, "signaling service")
        return
    }

    self.ready = true
    gd.print(fmt.tprintf("REPLAY_DUEL_SERVICE_READY port=%d rooms=%d tls=%t", port, count, !local))
}

replay_duel_service_process :: proc(self: ^ReplayDuelService, dt: f64) {
    if !self.ready {
        return
    }

    transport.poll(&self.wire)
    buffer: [transport.MAX_PACKET_BYTES]u8

    for _ in 0 ..< 32 {
        message := transportgd.websocket_receive(&self.socket, buffer[:])

        if message.state == .Empty {
            break
        }

        if message.state != .Received {
            continue
        }

        if message.text {
            rgd.p2p_rendezvous_hub_receive(&self.signaling, message.from, buffer[:message.count])
        } else if !p2p_provision.hub_receive(&self.rooms, message.from, buffer[:message.count]) &&
           !p2p_provision.hub_control_receive(&self.rooms, message.from, buffer[:message.count]) {
            p2p_provision.pair_service_receive(&self.pairs, message.from, buffer[:message.count])
        }
    }

    rgd.p2p_rendezvous_hub_pump(&self.signaling)
    stop := gd.env_string("DUEL_SERVICE_STOP_FILE", "")

    if stop != "" {
        path := gd.new_string_odin(stop)
        defer gd.free_string(path)

        if gd.file_access_file_exists(path) {
            gd.print("REPLAY_DUEL_SERVICE_STOPPED")
            gd.scene_tree_quit(gd.get_tree(self.owner), 0)
        }
    }
}

replay_duel_service_exit_tree :: proc(self: ^ReplayDuelService) {
    rgd.p2p_rendezvous_hub_destroy(&self.signaling)
    p2p_provision.pair_service_close(&self.pairs)
    p2p_provision.hub_close(&self.rooms)
    transportgd.websocket_close(&self.socket)
    p2p_provision_sqlite.close(&self.store)
    unref(self.tls)
}

unref :: proc(o: gd.Ref_Counted) {
    if o != nil && gd.ref_counted_unreference(o) {
        gdext.object_destroy(o)
    }
}

fail :: proc(self: ^ReplayDuelService, message: string) {
    gd.print(fmt.tprintf("REPLAY_DUEL_SERVICE_FAIL %s", message))
    self.ready = false
    gd.scene_tree_quit(gd.get_tree(self.owner), 1)
}
