package replay_transfer_test
import "core:testing"
import "core:mem"
import transfer "godot:replay/transfer"
import schema "godot:replay/schema"
import transport "godot:replay/transport"
import r "godot:replay"

Layout_Row :: struct {
    position: u32,
    health:   u8,
    spare:    [7]u8,
}

Layout_World :: struct {
    rows: [1024]Layout_Row,
}

layout_payload :: proc(codec: ^schema.Schema) -> []u8 {
    assert(schema.init(codec, Layout_World).error == .None)
    world := new(Layout_World)
    defer free(world)
    rng := r.rng_make(919)

    for &row in world.rows {
        row.position = u32(r.rng_next(&rng))
        row.health = u8(r.rng_next(&rng) % 4)
    }

    bytes := make([]u8, codec.wire_size)
    assert(schema.encode(codec, world^, bytes).error == .None)
    return bytes
}

@(test)
layout_transfer_roundtrips_raw_identity_under_loss_and_retains_prior_receipts :: proc(t: ^testing.T) {
    codec: schema.Schema
    payload := layout_payload(&codec)
    defer schema.destroy(&codec)
    defer delete(payload)
    f: Fixture
    faults := transport.DEFAULT_FAULTS
    faults.latency_ticks, faults.jitter_ticks, faults.loss_permyriad, faults.duplicate_permyriad = 30, 20, 1000, 1000
    init(&f, faults)
    defer destroy(&f)
    f.sender.compress, f.sender.shuffle = true, true
    f.sender.layout = {&codec, schema.HEADER_BYTES}
    f.receiver.layout = f.sender.layout

    for tick in 1 ..= 2 {
        bytes := packet(payload, u64(tick))
        defer delete(bytes)
        testing.expect_value(t, transfer.sender_begin(&f.sender, bytes, f.clock), transfer.Error.None)
        testing.expect(t, f.sender.wire_layout != 0 && f.sender.stats.shuffle_bytes_saved > 0)
        testing.expect_value(t, f.sender.archive.hash, transfer.hash(bytes))

        for _ in 0 ..< 1500 {
            pump(&f)

            if f.sender.phase == .Complete {
                break
            }
        }

        testing.expect_value(t, f.sender.phase, transfer.Phase.Complete)
        testing.expect_value(t, f.digest, transfer.hash(payload))
        testing.expect_value(t, f.installed, u32(tick))
        testing.expect_value(t, f.receiver.latest.archive, f.sender.archive)
    }

    testing.expect_value(t, f.receiver.previous_receipt.archive.sequence, u64(1))
    testing.expect_value(t, f.receiver.stats.shuffled_archives, u64(2))
}

@(test)
layout_offers_reject_unagreed_or_changed_plans_before_installation :: proc(t: ^testing.T) {
    codec: schema.Schema
    payload := layout_payload(&codec)
    defer schema.destroy(&codec)
    defer delete(payload)

    for mode in 0 ..< 4 {
        f: Fixture
        init(&f)
        defer destroy(&f)
        f.sender.compress, f.sender.shuffle = true, true
        f.sender.layout = {&codec, schema.HEADER_BYTES}

        if mode != 0 {
            f.receiver.layout = f.sender.layout
        }

        if mode == 1 {
            f.receiver.layout.offset += 1
        }

        bytes := packet(payload, 1)
        defer delete(bytes)
        transfer.sender_begin(&f.sender, bytes, 0)
        capture: Capture
        f.sender.wire = capture_wire(&capture)
        transfer.sender_update(&f.sender, 0)
        testing.expect_value(t, transfer.destination(capture.bytes[:capture.count]), transfer.Destination.Receiver)

        if mode == 2 {
            capture.bytes[capture.count - 1] ~= 1
            meta, fp, _ := schema.inspect(capture.bytes[:capture.count])
            schema.pack_bytes(
                fp,
                meta,
                capture.bytes[schema.HEADER_BYTES:capture.count],
                capture.bytes[:capture.count],
            )
        }

        result := transfer.blob_receive(&f.receiver, 1, capture.bytes[:capture.count], 0)

        if mode < 3 {
            testing.expect_value(t, result, transfer.Received.Rejected)
            testing.expect(t, !f.receiver.active && len(f.receiver.decoded) == 0 && f.installed == 0)
        } else {
            testing.expect_value(t, result, transfer.Received.Accepted)
            f.receiver.layout = {} // Revoked local plan cannot partially install in flight.
            f.sender.wire = transport.memory_transport(&f.endpoints[0])

            for _ in 0 ..< 1500 {
                pump(&f)

                if f.sender.phase == .Failed {
                    break
                }
            }

            testing.expect(t, f.installed == 0 && f.receiver.latest.archive.sequence == 0)
        }
    }
}

@(test)
layout_is_optional_and_never_expands_the_selected_representation :: proc(t: ^testing.T) {
    codec: schema.Schema
    payload := layout_payload(&codec)
    defer schema.destroy(&codec)
    defer delete(payload)
    f: Fixture
    init(&f)
    defer destroy(&f)
    f.sender.compress = true
    bytes := packet(payload, 1)
    defer delete(bytes)
    f.sender.layout = {&codec, schema.HEADER_BYTES}
    transfer.sender_begin(&f.sender, bytes, 0)
    plain := len(f.sender.wire_bytes)
    testing.expect_value(t, f.sender.wire_layout, u64(0))
    transfer.sender_cancel(&f.sender)
    f.sender.shuffle = true
    transfer.sender_begin(&f.sender, bytes, 0)
    testing.expect(t, f.sender.wire_layout != 0 && len(f.sender.wire_bytes) + 8 < plain)
    transfer.sender_cancel(&f.sender)
    f.sender.layout.offset = max(int)
    transfer.sender_begin(&f.sender, bytes, 0)
    testing.expect(t, f.sender.wire_layout == 0 && len(f.sender.wire_bytes) == plain)
    // Reusing the sender's owned canonical bytes must copy before freeing them.
    transfer.sender_cancel(&f.sender)
    transfer.sender_begin(&f.sender, bytes, 0)
    f.sender.phase = .Complete
    testing.expect_value(t, transfer.sender_begin(&f.sender, f.sender.bytes, 0), transfer.Error.None)
    testing.expect(t, mem.compare(f.sender.bytes, bytes) == 0 && f.sender.archive.hash == transfer.hash(bytes))
    transfer.sender_cancel(&f.sender)
    f.sender.layout = {&codec, schema.HEADER_BYTES}
    zeros := make([]u8, len(payload))
    defer delete(zeros)
    zero_packet := packet(zeros, 2)
    defer delete(zero_packet)
    transfer.sender_begin(&f.sender, zero_packet, 0)
    testing.expect(t, f.sender.wire_layout == 0 && len(f.sender.wire_bytes) > 0)
}

@(test)
layout_can_compress_an_archive_that_plain_blocks_cannot_reduce :: proc(t: ^testing.T) {
    codec: schema.Schema
    assert(schema.init(&codec, Layout_World).error == .None)
    defer schema.destroy(&codec)
    world := new(Layout_World)
    defer free(world)
    rng := r.rng_make(1741)

    for &row in world.rows {
        row.position = u32(r.rng_next(&rng))

        for &byte in row.spare {
            byte = u8(r.rng_next(&rng))
        }
    }

    payload := make([]u8, codec.wire_size)
    defer delete(payload)
    assert(schema.encode(&codec, world^, payload).error == .None)
    bytes := packet(payload, 1)
    defer delete(bytes)
    f: Fixture
    init(&f)
    defer destroy(&f)
    f.sender.compress = true
    f.sender.layout = {&codec, schema.HEADER_BYTES}
    f.receiver.layout = f.sender.layout
    transfer.sender_begin(&f.sender, bytes, 0)
    testing.expect_value(t, len(f.sender.wire_bytes), 0)
    transfer.sender_cancel(&f.sender)
    f.sender.shuffle = true
    transfer.sender_begin(&f.sender, bytes, 0)
    testing.expect(t, f.sender.wire_layout != 0 && len(f.sender.wire_bytes) + 12 < len(bytes))

    for _ in 0 ..< 1500 {
        pump(&f)

        if f.sender.phase == .Complete {
            break
        }
    }

    testing.expect_value(t, f.sender.phase, transfer.Phase.Complete)
    testing.expect_value(t, f.installed, u32(1))
    testing.expect_value(t, f.digest, transfer.hash(payload))
}
