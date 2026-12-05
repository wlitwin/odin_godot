package replay_transfer_wasm
import transfer "godot:replay/transfer"

check :: proc() {
    s: transfer.Sender
    r: transfer.Blob_Receiver
    transfer.sender_init(&s, {1, 1, 1, 1}, 1, {}, archive_kind = 777, max_bytes = 4096)
    transfer.blob_init(&r, {1, 1, 1, 1}, 1, {}, 777, proc(user: rawptr, a: transfer.Archive, b: []u8) -> bool {
            return true
        }, nil, max_bytes = 4096)
    transfer.sender_destroy(&s)
    transfer.blob_destroy(&r)
}
