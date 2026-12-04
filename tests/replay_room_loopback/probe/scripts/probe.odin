//gd:extends Node
//gd:class LoopbackProbe
package loopback_probe

import "core:fmt"
import gd "godot:godot"
import "godot:gdext"
import transportgd "godot:replay/godot/transport"

// Drives websocket_host's choice of listening addresses on ports LOOPBACK_PROBE_PORT
// to LOOPBACK_PROBE_PORT + 4, then quits. The optional address the host lacks is
// 2001:db8::1, from the IPv6 documentation range, which no host is given; it stands in
// for ::1 on a host without IPv6 loopback.
LoopbackProbe :: struct {
    owner:    gd.Node,
    failures: int,
}

loopback_probe_ready :: proc(self: ^LoopbackProbe) {
    base := int(gd.env_int("LOOPBACK_PROBE_PORT", 0))

    if base < 1024 || base > 65000 {
        check(self, false, "LOOPBACK_PROBE_PORT must name a free port range")
        finish(self)
        return
    }

    // An optional address the host lacks is skipped; the bind address still listens.
    {
        port := base
        w: transportgd.Websocket
        ok := transportgd.websocket_host(&w, u16(port), "127.0.0.1", optional_ip = "2001:db8::1")
        check(self, ok, "a host whose optional address is unavailable must still listen")
        check(self, w.listeners[1] == nil, "no listener may stand for an unavailable address")
        check(self, !can_listen("127.0.0.1", port), "the bind address must be listening")
        transportgd.websocket_close(&w)
    }

    // A port in use on the optional address fails the host.
    {
        port := base + 1
        other := occupy("::1", port)
        check(self, other != nil, "could not occupy [::1] for the in-use case")
        w: transportgd.Websocket
        ok := transportgd.websocket_host(&w, u16(port), transportgd.WEBSOCKET_LOOPBACK)
        check(self, !ok, "a port in use on ::1 must fail the host")
        transportgd.websocket_close(&w)
        release(other)
        check(self, can_listen("127.0.0.1", port), "a failed host must release 127.0.0.1")
    }

    // A port in use on the bind address fails the host.
    {
        port := base + 2
        other := occupy("127.0.0.1", port)
        check(self, other != nil, "could not occupy 127.0.0.1 for the in-use case")
        w: transportgd.Websocket
        ok := transportgd.websocket_host(&w, u16(port), transportgd.WEBSOCKET_LOOPBACK)
        check(self, !ok, "a port in use on 127.0.0.1 must fail the host")
        transportgd.websocket_close(&w)
        release(other)
        check(self, can_listen("::1", port), "a failed host must not keep ::1")
    }

    // With both addresses free, localhost listens on both.
    {
        port := base + 3
        w: transportgd.Websocket
        ok := transportgd.websocket_host(&w, u16(port), transportgd.WEBSOCKET_LOOPBACK)
        check(self, ok, "localhost must listen when both loopback addresses are free")
        check(self, !can_listen("127.0.0.1", port), "localhost must listen on 127.0.0.1")
        check(self, !can_listen("::1", port), "localhost must listen on ::1")
        transportgd.websocket_close(&w)
    }

    // localhost already names its optional address.
    {
        w: transportgd.Websocket
        ok := transportgd.websocket_host(&w, u16(base + 4), transportgd.WEBSOCKET_LOOPBACK, optional_ip = "::1")
        check(self, !ok, "localhost with another optional address must be refused")
        transportgd.websocket_close(&w)
    }

    finish(self)
}

check :: proc(self: ^LoopbackProbe, ok: bool, what: string) {
    if !ok {
        self.failures += 1
        gd.print(fmt.tprintf("LOOPBACK_PROBE_FAIL: %s", what))
    }
}

finish :: proc(self: ^LoopbackProbe) {
    if self.failures == 0 {
        gd.print("LOOPBACK_PROBE_OK")
    }

    gd.scene_tree_quit(gd.get_tree(self.owner), self.failures == 0 ? 0 : 1)
}

// A listener on `address` and `port`, or nil when that cannot listen.
occupy :: proc(address: string, port: int) -> gd.Tcp_Server {
    server := gd.new_tcp_server()
    gd.ref_counted_init_ref(server)
    ip := gd.new_string_odin(address)
    defer gd.free_string(ip)

    if gd.tcp_server_listen(server, gd.Int(port), ip) != .Ok {
        release(server)
        return nil
    }

    return server
}

release :: proc(server: gd.Tcp_Server) {
    if server == nil {
        return
    }

    gd.socket_server_stop(server)

    if gd.ref_counted_unreference(server) {
        gdext.object_destroy(server)
    }
}

can_listen :: proc(address: string, port: int) -> bool {
    server := occupy(address, port)
    release(server)
    return server != nil
}
