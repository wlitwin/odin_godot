package replay_transfer_test

import "core:testing"
import transfer "godot:replay/transfer"
import schema "godot:replay/schema"
import transport "godot:replay/transport"

SCOPE :: transfer.Scope{7, 2, 3, 4}
PAYLOAD_KIND :: u16(777)
FINGERPRINT :: u64(0x626c6f62)

Fixture :: struct {
    memory:    transport.Memory,
    endpoints: [2]transport.Memory_Endpoint,
    sender:    transfer.Sender,
    receiver:  transfer.Blob_Receiver,
    clock:     u64,
    installed: u32,
    reject:    bool,
    digest:    [32]u8,
}

init :: proc(f: ^Fixture, faults := transport.DEFAULT_FAULTS, cap: int = 65536) {
    assert(transport.memory_init(&f.memory, 42, {2, 256, 1200, 131072}, faults))

    for &endpoint, i in f.endpoints {
        assert(transport.memory_open(&f.memory, &endpoint, transport.Peer_Id(i + 1)))
    }

    assert(
        transfer.sender_init(
            &f.sender,
            SCOPE,
            2,
            transport.memory_transport(&f.endpoints[0]),
            archive_kind = PAYLOAD_KIND,
            max_bytes = cap,
        ) ==
        .None,
    )
    assert(
        transfer.blob_init(
            &f.receiver,
            SCOPE,
            1,
            transport.memory_transport(&f.endpoints[1]),
            PAYLOAD_KIND,
            proc(user: rawptr, archive: transfer.Archive, bytes: []u8) -> bool {
                f := cast(^Fixture)user
                _, body, report := schema.unpack_bytes(
                    FINGERPRINT,
                    bytes,
                    {kind = PAYLOAD_KIND, epoch = SCOPE.epoch, content = SCOPE.content},
                )

                if f.reject || report.error != .None {
                    return false
                }

                f.digest = transfer.hash(body)
                f.installed += 1
                return true
            },
            f,
            max_bytes = cap,
        ) ==
        .None,
    )
}

destroy :: proc(f: ^Fixture) {
    transfer.sender_destroy(&f.sender)
    transfer.blob_destroy(&f.receiver)

    for &ep in f.endpoints {
        wire := transport.memory_transport(&ep)
        transport.close(&wire)
    }

    transport.memory_destroy(&f.memory)
}

pump :: proc(f: ^Fixture) {
    f.clock += 10
    transport.memory_advance(&f.memory, f.clock)
    buffer: [1200]u8
    a, b := transport.memory_transport(&f.endpoints[0]), transport.memory_transport(&f.endpoints[1])

    for {
        p := transport.receive(&a, buffer[:])

        if p.state != .Received {
            break
        }

        transfer.sender_receive(&f.sender, p.from, buffer[:p.count], f.clock)
    }

    for {
        p := transport.receive(&b, buffer[:])

        if p.state != .Received {
            break
        }

        transfer.blob_receive(&f.receiver, p.from, buffer[:p.count], f.clock, p.channel)
    }

    transfer.sender_update(&f.sender, f.clock)
    transfer.blob_update(&f.receiver, f.clock)
}

packet :: proc(payload: []u8, tick: u64) -> []u8 {
    bytes := make([]u8, schema.HEADER_BYTES + len(payload))
    assert(
        schema.pack_bytes(FINGERPRINT, {kind = PAYLOAD_KIND, epoch = SCOPE.epoch, tick = tick, content = SCOPE.content}, payload, bytes).error ==
        .None,
    )
    return bytes
}

@(test)
content_transfer_survives_faults_and_installs_only_validated_candidates :: proc(t: ^testing.T) {
    f: Fixture
    faults := transport.DEFAULT_FAULTS
    faults.latency_ticks, faults.jitter_ticks, faults.loss_permyriad, faults.duplicate_permyriad = 30, 20, 1000, 1000
    init(&f, faults)
    defer destroy(&f)
    payload := make([]u8, 32000)
    defer delete(payload)

    for &b, i in payload {
        b = u8(i % 251)
    }

    bytes := packet(payload, 1)
    defer delete(bytes)
    testing.expect_value(t, transfer.sender_begin(&f.sender, bytes, 0), transfer.Error.None)

    for _ in 0 ..< 1500 {
        pump(&f)

        if f.sender.phase == .Complete {
            break
        }
    }

    testing.expect_value(t, f.sender.phase, transfer.Phase.Complete)
    testing.expect_value(t, f.installed, u32(1))
    testing.expect_value(t, f.digest, transfer.hash(payload))
    before := f.receiver.latest
    f.reject = true
    next := packet(payload, 2)
    defer delete(next)
    testing.expect_value(t, transfer.sender_begin(&f.sender, next, f.clock), transfer.Error.None)

    for _ in 0 ..< 1500 {
        pump(&f)

        if f.sender.phase == .Failed {
            break
        }
    }

    testing.expect_value(t, f.sender.phase, transfer.Phase.Failed)
    testing.expect_value(t, f.sender.remote_failure, transfer.Failure.Archive)
    testing.expect_value(t, f.installed, u32(1))
    testing.expect_value(t, f.receiver.latest, before)
}

@(test)
per_transfer_byte_cap_limits_allocation_and_rejects_oversized_offers :: proc(t: ^testing.T) {
    f: Fixture
    init(&f, cap = 4096)
    defer destroy(&f)
    testing.expect_value(t, len(f.receiver.bytes), 4096)
    payload := make([]u8, 4096)
    defer delete(payload)
    bytes := packet(payload, 1)
    defer delete(bytes)
    testing.expect_value(t, transfer.sender_begin(&f.sender, bytes, 0), transfer.Error.Capacity)
    capture: Capture
    sender: transfer.Sender
    defer transfer.sender_destroy(&sender)
    transfer.sender_init(&sender, SCOPE, 2, capture_wire(&capture), archive_kind = PAYLOAD_KIND)
    transfer.sender_begin(&sender, bytes, 0)
    transfer.sender_update(&sender, 0)
    testing.expect_value(
        t,
        transfer.blob_receive(&f.receiver, 1, capture.bytes[:capture.count], 0),
        transfer.Received.Rejected,
    )
    testing.expect(t, !f.receiver.active && f.installed == 0)
    testing.expect_value(
        t,
        transfer.blob_receive(&f.receiver, 2, capture.bytes[:capture.count], 0),
        transfer.Received.Rejected,
    )
}

@(test)
sender_update_respects_a_smaller_callers_output_allowance :: proc(t: ^testing.T) {
    f: Fixture
    init(&f)
    defer destroy(&f)
    payload: [32000]u8
    bytes := packet(payload[:], 1)
    defer delete(bytes)
    transfer.sender_begin(&f.sender, bytes, 0)
    testing.expect_value(t, transfer.sender_update(&f.sender, 0, 0), transfer.Error.None)
    testing.expect_value(t, f.sender.stats.tx_bytes, u64(0))
    testing.expect_value(t, transfer.sender_update(&f.sender, 0, 100), transfer.Error.None)
    testing.expect_value(t, f.sender.stats.tx_bytes, u64(0))
    testing.expect_value(t, transfer.sender_update(&f.sender, 0, 164), transfer.Error.None)
    testing.expect_value(t, f.sender.stats.tx_bytes, u64(164))

    for _ in 0 ..< 10 {
        pump(&f)
    }

    before := f.sender.stats.tx_bytes
    transfer.sender_update(&f.sender, f.clock, 0)
    testing.expect_value(t, f.sender.stats.tx_bytes, before)
}
