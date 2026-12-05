package kit_session

// appq is the queue behind the SES_APP rider, as a type.
//
// Every package that uses the app channel follows the same rule: the handler
// only files (it runs inside session_handle_packet, in the middle of the
// packet switch, on the session's stack), and the game drains the queue on its
// own stack in the pump (docs/kit/session.md describes this rule). Running game code
// inside the session pump from a callback would re-enter the session, so this
// queue gives kit/comms, kit/xfer, the album and the fire lane one shared
// implementation of "append from the handler, take the oldest from the poll
// procedure".
//
//     events: ksess.App_Queue(Event)         // the rider's field
//     ksess.appq_push(&c.events, ev)         // from the handler
//     ev, ok := ksess.appq_poll(&c.events)   // from the game's poll proc
//
// It is a container, not a subsystem: no Session pointer, no run state, no
// entry in run_destroy, and it allocates only through the dynamic array's own
// creation allocator. That lets the session (which stores an allocator) and
// ambient packages (comms, xfer, combat) share one type without either
// inheriting the other's allocator rule; see the allocator tiers in session.md.

// The queue. Riders keep their public poll proc (`comms_poll`, `xfer_poll`,
// `fire_poll`) and delegate here, so the name games call stays the same.
App_Queue :: struct($T: typeid) {
    items: [dynamic]T,
}

// Handler side: file one. Called from a Relay_Proc or App_Handler, never from
// game code; nothing here calls out.
appq_push :: proc(q: ^App_Queue($T), item: T) {
    append(&q.items, item)
}

// Game side: drain one (call until ok = false each frame).
appq_poll :: proc(q: ^App_Queue($T)) -> (item: T, ok: bool) {
    if len(q.items) == 0 {
        return
    }

    item = q.items[0]
    ordered_remove(&q.items, 0)
    return item, true
}

// What is still queued, oldest first, for a rider that must ask before it
// frees something a queued event still points at (kit/xfer's retire path: a
// superseded payload whose Ev_Done has not drained yet). Read-only; push and
// poll own the shape.
appq_items :: proc(q: ^App_Queue($T)) -> []T {
    return q.items[:]
}

appq_len :: proc(q: ^App_Queue($T)) -> int {
    return len(q.items)
}

appq_destroy :: proc(q: ^App_Queue($T)) {
    delete(q.items)
    q^ = {}
}
