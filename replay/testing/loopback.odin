package replay_testing

import tr "godot:replay/transport"

// Two disposable endpoints for a real client and authority, independent
// of their codecs. Keep the pair at a stable address until loopback_close.
Loopback :: struct {
    memory: tr.Memory,
    endpoints: [2]tr.Memory_Endpoint,
    links: [2]tr.Transport,
    live: bool,
}

loopback_open :: proc(l: ^Loopback, seed: u64, packets := 256, packet_bytes := tr.MAX_PACKET_BYTES) -> bool {
    if l.live || seed == 0 || !tr.memory_init(&l.memory, seed, {2, packets, packet_bytes, 64}) {return false}
    for &ep, i in l.endpoints {
        if !tr.memory_open(&l.memory, &ep, tr.Peer_Id(i+1)) {
            tr.memory_destroy(&l.memory)
            return false
        }
        l.links[i] = tr.memory_transport(&ep)
    }
    l.live = true
    return true
}

loopback_close :: proc(l: ^Loopback) {
    if !l.live {return}
    for &link in l.links {tr.close(&link)}
    tr.memory_destroy(&l.memory)
    l^ = {}
}

loopback_faults :: proc(l: ^Loopback, delay_ms, jitter_ms, loss, reorder, duplicate: u32) -> bool {
    if !l.live || delay_ms > 5000 {return false}
    return tr.memory_set_faults(&l.memory, {
        latency_ticks = delay_ms, jitter_ticks = jitter_ms,
        loss_permyriad = loss, duplicate_permyriad = duplicate,
        retry_ticks = max(34, delay_ms * 2), reorder_permyriad = reorder, reorder_ticks = 50,
    })
}

loopback_send :: proc(l: ^Loopback, from_server: bool, channel: tr.Channel, data: []u8) -> tr.Send_Result {
    i := int(from_server)
    if !l.live {return .Disconnected}
    return tr.send(&l.links[i], tr.Peer_Id(2-i), channel, data)
}

loopback_receive :: proc(l: ^Loopback, server: bool, out: []u8) -> tr.Received {
    if !l.live {return {state = .Disconnected}}
    return tr.receive(&l.links[int(server)], out)
}
