package replay_view

// A reference into the game's presentation table. A slot identifies the actor
// or pool location; life distinguishes successive occupants of that location.
Body_Id :: struct {
    slot: i32,
    life: u64,
}

// Declare the size of each family once as an enum-indexed array. Invalid family
// members and out-of-range indices yield an unbound ID, never an adjacent slot.
body_id :: proc($sizes: [$Family]int, family: Family, index: int, life: u64 = 0) -> Body_Id {
    offset := 0

    #unroll for size, member in sizes {
        if size < 0 || size > int(max(i32)) - offset {
            return {-1, life}
        }

        if family == member {
            if index < 0 || index >= size {
                return {-1, life}
            }

            return {i32(offset + index), life}
        }

        offset += size
    }

    return {-1, life}
}

contact_body :: proc(
    snapshot: ^Contact_Bodies($D, $N),
    id: Body_Id,
    position: [D]f32,
    visible := true,
    last_visible_tick: u64 = 0,
) -> bool {
    if snapshot == nil || id.slot < 0 || int(id.slot) >= N {
        return false
    }

    snapshot.bodies[id.slot] = {position, id.life, visible, last_visible_tick}
    return true
}

contact_point :: proc(id: Body_Id, position: [$D]f32) -> Contact_Point(D) {
    return {id.slot, id.life, position}
}
