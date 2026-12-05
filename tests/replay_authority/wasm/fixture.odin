package replay_authority_wasm

import authority "godot:replay/authority"
import recovery "godot:replay/recovery"
import net "godot:replay/net"
import sample "godot:tests/replay_recovery/shared/archive"
import transport "godot:replay/transport"

@(require) instantiate :: proc() {
    record := authority.record_make(1, sample.CONTENT, {1, 1})
    c: authority.Coordinator
    authority.coordinator_init(&c, record, proc(user: rawptr, expected: u64, next: authority.Record) -> bool {
            return false
        }, nil, 0)
    clock := authority.native_clock()
    clock.read(clock.user) // unsupported browser clock must fail closed
    l: authority.Lease
    authority.lease_init(&l, {1, 1}, 1, sample.CONTENT, {
            read = proc(user: rawptr) -> (u64, bool) {
                return 0, true
            },
        }, true)
    request, _ := authority.lease_request(&l)
    view, _ := authority.coordinator_view(&c, 0)
    authority.lease_accept(&l, request, view)
    authority.lease_permit(&l)
    prepared: authority.Prepared
    rx: recovery.Receiver(sample.World, sample.Control, sample.Action, sample.Event, sample.SEATS)
    authority.prepared_copy(&prepared, &rx, recovery.Archive{})
    s: sample.Server
    authority.prepared_restore(&prepared, &s, sample.model(), {}, &l, options = {host_seat = 0})
    authority.prepared_capture(&prepared, &s, 1, 1)
    service: authority.Service
    keys := [1]authority.Credential{{identity = {1, 1}, key = {0 = 1}}}
    authority.service_init(&service, record, proc(user: rawptr, expected: u64, next: authority.Record) -> bool {
            return false
        }, nil, l.clock, transport.Transport{}, keys[:])
    authority.service_pump(&service)
    client: authority.Rpc_Client
    authority.rpc_client_init(&client, &l, authority.Key{0 = 1}, authority.Nonce{0 = 2}, transport.Transport{})
    authority.rpc_begin(&client, {verb = .Query})
    authority.rpc_client_pump(&client)
    authority.rpc_completed(&client)
    authority.rpc_client_destroy(&client)
    authority.service_destroy(&service)
    authority.prepared_destroy(&prepared)
    net.server_destroy(&s)
}
