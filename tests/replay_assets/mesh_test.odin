package replay_assets_test

import "core:testing"
import assets "godot:replay/assets"
import schema "godot:replay/schema"
import transport "godot:replay/transport"

Network :: struct {
    memory:    transport.Memory,
    endpoints: [4]transport.Memory_Endpoint,
    caches:    [3]assets.Cache,
    meshes:    [3]assets.Mesh,
    now:       u64,
}

network_init :: proc(n: ^Network) {
    faults := transport.DEFAULT_FAULTS
    faults.latency_ticks, faults.jitter_ticks, faults.loss_permyriad, faults.duplicate_permyriad = 30, 20, 1000, 1000
    assert(transport.memory_init(&n.memory, 123, {4, 256, 65536, 65536}, faults))

    for &e, i in n.endpoints {
        assert(transport.memory_open(&n.memory, &e, transport.Peer_Id(i + 1)))
    }

    for &c, i in n.caches {
        assert(assets.cache_init(&c, {8, 128 * 1024, 512 * 1024}) == .None)
        assert(assets.mesh_init(&n.meshes[i], &c, transport.memory_transport(&n.endpoints[i])) == .None)
    }
}

network_destroy :: proc(n: ^Network) {
    for &m in n.meshes {
        assets.mesh_destroy(&m)
    }

    for &c in n.caches {
        assets.cache_destroy(&c)
    }

    for &e in n.endpoints {
        wire := transport.memory_transport(&e)
        transport.close(&wire)
    }

    transport.memory_destroy(&n.memory)
}

network_step :: proc(n: ^Network, from: int = 0) {
    n.now += 10
    transport.memory_advance(&n.memory, n.now)

    for i in from ..< len(n.meshes) {
        assert(assets.mesh_frame(&n.meshes[i], n.now) == .None)
    }
}

@(test)
watched_assets_cross_both_directions_fill_a_late_cache_and_survive_source_loss :: proc(t: ^testing.T) {
    n: Network
    network_init(&n)
    defer network_destroy(&n)
    first := make([]u8, 25000)
    second := make([]u8, 42000)
    defer delete(first)
    defer delete(second)

    for &b, i in first {
        b = u8(i % 251)
    }

    for &b, i in second {
        b = u8(i % 239)
    }

    ref1, _ := assets.cache_put(&n.caches[0], first)
    ref2, _ := assets.cache_put(&n.caches[1], second)
    refs := [2]assets.Ref{ref1, ref2}

    for i in 0 ..< 2 {
        assets.mesh_watch(&n.meshes[i], refs[:])
    }

    assets.mesh_bind(&n.meshes[0], 2, {7, 1, 102, 99})
    assets.mesh_bind(&n.meshes[1], 1, {7, 1, 102, 99})

    for _ in 0 ..< 2000 {
        network_step(&n)

        if assets.mesh_complete(&n.meshes[0]) && assets.mesh_complete(&n.meshes[1]) {
            break
        }
    }

    testing.expect(t, assets.mesh_complete(&n.meshes[0]) && assets.mesh_complete(&n.meshes[1]))
    testing.expect_value(t, n.caches[0].bytes, 67000)
    testing.expect_value(t, n.caches[1].bytes, 67000)
    assets.mesh_watch(&n.meshes[2], refs[:])
    assets.mesh_bind(&n.meshes[0], 3, {7, 1, 103, 99})
    assets.mesh_bind(&n.meshes[2], 1, {7, 1, 103, 99})

    for _ in 0 ..< 2000 {
        network_step(&n)

        if assets.mesh_complete(&n.meshes[2]) {
            break
        }
    }

    testing.expect(t, assets.mesh_complete(&n.meshes[2]))

    for &m in n.meshes {
        testing.expect(
            t,
            m.stats.tx_bytes <= u64(m.cfg.bytes_per_update * 2) + n.now * u64(m.cfg.bytes_per_second) / 1000,
        )
    }

    // The first source is gone. Surviving caches serve a new binding/epoch.
    wire := transport.memory_transport(&n.endpoints[0])
    transport.close(&wire)
    assets.mesh_unbind(&n.meshes[1], 1)
    assets.mesh_unbind(&n.meshes[2], 1)
    assets.mesh_watch(&n.meshes[2], nil)
    assets.cache_discard(&n.caches[2], ref1)
    assets.mesh_watch(&n.meshes[2], refs[:])
    assets.mesh_bind(&n.meshes[1], 3, {7, 2, 203, 99})
    assets.mesh_bind(&n.meshes[2], 2, {7, 2, 203, 99})

    for _ in 0 ..< 2000 {
        network_step(&n, 1)

        if assets.mesh_complete(&n.meshes[2]) {
            break
        }
    }

    testing.expect(t, assets.mesh_complete(&n.meshes[2]))
    actual, err := assets.cache_copy(&n.caches[2], ref1)
    defer delete(actual)
    testing.expect_value(t, err, assets.Error.None)
    testing.expect_value(t, assets.reference(actual), ref1)
    // A validly framed old-epoch request cannot schedule work on the new binding.
    request := struct {
        room, binding: u64,
        ref:           assets.Ref,
    }{7, 203, ref1}
    codec: schema.Schema
    schema.init(&codec, type_of(request))
    defer schema.destroy(&codec)
    buffer: [160]u8
    schema.pack(&codec, request, {kind = assets.REQUEST_KIND, epoch = 1, content = 99}, buffer[:])
    stale_wire := transport.memory_transport(&n.endpoints[2])
    before := n.meshes[1].stats.rejected
    faults := transport.DEFAULT_FAULTS
    transport.memory_set_faults(&n.memory, faults)
    transport.send(&stale_wire, 2, .Unreliable, buffer[:schema.HEADER_BYTES + codec.wire_size])

    for _ in 0 ..< 20 {
        network_step(&n, 1)
    }

    testing.expect(t, n.meshes[1].stats.rejected > before)
}

@(test)
unwatched_cache_entries_are_not_served_and_watch_updates_do_not_multiply_pins :: proc(t: ^testing.T) {
    n: Network
    network_init(&n)
    defer network_destroy(&n)
    bytes := [4]u8{1, 2, 3, 4}
    ref, _ := assets.cache_put(&n.caches[0], bytes[:])
    refs := [1]assets.Ref{ref}
    assets.mesh_bind(&n.meshes[0], 2, {7, 1, 102, 99})
    assets.mesh_bind(&n.meshes[1], 1, {7, 1, 102, 99})
    assets.mesh_watch(&n.meshes[1], refs[:])

    for _ in 0 ..< 100 {
        network_step(&n)
    }

    testing.expect(t, !assets.cache_has(&n.caches[1], ref))

    for _ in 0 ..< 10 {
        assets.mesh_watch(&n.meshes[0], refs[:])
    }

    for _ in 0 ..< 1000 {
        network_step(&n)

        if assets.mesh_complete(&n.meshes[1]) {
            break
        }
    }

    testing.expect(t, assets.mesh_complete(&n.meshes[1]))
    testing.expect_value(t, assets.cache_discard(&n.caches[0], ref), assets.Error.Pinned)
    assets.mesh_watch(&n.meshes[0], nil)
    testing.expect_value(t, assets.cache_discard(&n.caches[0], ref), assets.Error.None)
}

@(test)
per_peer_policy_and_content_validation_gate_actual_transfer :: proc(t: ^testing.T) {
    n: Network
    network_init(&n)
    defer network_destroy(&n)
    payload := make([]u8, 24000)
    defer delete(payload)

    for &b, i in payload {
        b = u8(i % 251)
    }

    ref, _ := assets.cache_put(&n.caches[0], payload)
    refs := [1]assets.Ref{ref}

    for &m in n.meshes {
        assets.mesh_watch(&m, refs[:])
    }

    n.meshes[0].authorize = proc(user: rawptr, peer: transport.Peer_Id, ref: assets.Ref) -> bool {
        return peer == 2
    }
    n.meshes[1].validator = proc(user: rawptr, ref: assets.Ref, bytes: []u8) -> bool {
        return false
    }

    for i in 1 ..< 3 {
        assets.mesh_bind(&n.meshes[0], transport.Peer_Id(i + 1), {7, 1, u64(101 + i), 99})
        assets.mesh_bind(&n.meshes[i], 1, {7, 1, u64(101 + i), 99})
    }

    for _ in 0 ..< 300 {
        network_step(&n)
    }

    testing.expect(t, !assets.cache_has(&n.caches[1], ref) && !assets.cache_has(&n.caches[2], ref))
    testing.expect(t, n.meshes[1].stats.rejected > 0)
    testing.expect_value(t, n.meshes[2].stats.installed, u64(0))
    n.meshes[1].validator = nil

    for _ in 0 ..< 1000 {
        network_step(&n)

        if assets.mesh_complete(&n.meshes[1]) {
            break
        }
    }

    testing.expect(t, assets.mesh_complete(&n.meshes[1]) && !assets.mesh_complete(&n.meshes[2]))
    testing.expect(t, assets.cache_has(&n.caches[0], ref))
}

@(test)
admitted_offers_upload_before_gameplay_references_are_required :: proc(t: ^testing.T) {
    n: Network
    network_init(&n)
    defer network_destroy(&n)
    payload := make([]u8, 24000)
    defer delete(payload)
    ref, _ := assets.cache_put(&n.caches[1], payload)
    refs := [1]assets.Ref{ref}
    assets.mesh_bind(&n.meshes[0], 2, {7, 1, 102, 99}, accept_offers = true)
    assets.mesh_bind(&n.meshes[1], 1, {7, 1, 102, 99})
    assets.mesh_announce(&n.meshes[1], refs[:])

    for _ in 0 ..< 1500 {
        network_step(&n)

        if assets.cache_has(&n.caches[0], ref) {
            break
        }
    }

    testing.expect(t, assets.cache_has(&n.caches[0], ref))
    testing.expect_value(t, n.meshes[0].count, 0)
    testing.expect_value(t, assets.cache_discard(&n.caches[0], ref), assets.Error.Pinned)
    // Revoking offer admission drops its retention pin.
    assets.mesh_bind(&n.meshes[0], 2, {7, 1, 102, 99}, accept_offers = false)
    testing.expect_value(t, assets.cache_discard(&n.caches[0], ref), assets.Error.None)

    for _ in 0 ..< 100 {
        network_step(&n)
    }

    testing.expect(t, !assets.cache_has(&n.caches[0], ref))
}
