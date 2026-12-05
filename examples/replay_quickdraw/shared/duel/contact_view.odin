package duel

import view "godot:replay/view"

Body_Kind :: enum {
    Gunner,
    Drone,
    Lob,
}

BODY_SIZES :: [Body_Kind]int {
    .Gunner = SEATS,
    .Drone  = SEATS,
    .Lob    = 64,
}
BODY_COUNT :: 2 * SEATS + 64
CONTACTS :: view.Contact_Model(World, Event, 2, BODY_COUNT){body_poses, contact}

body :: proc(kind: Body_Kind, index: int, life: u64 = 0) -> view.Body_Id {
    return view.body_id(BODY_SIZES, kind, index, life)
}

body_poses :: proc(w: ^World, image: ^view.Contact_Bodies(2, BODY_COUNT)) {
    for player, i in w.players {
        view.contact_body(image, body(.Gunner, i, u64(player.life)), player.position, visible = player.connected)
        view.contact_body(image, body(.Drone, i, u64(player.life)), player.drone, visible = player.connected)
    }

    for bullet, i in w.bullets.values {
        view.contact_body(image, body(.Lob, i, bullet.key), bullet.position, visible = w.bullets.alive[i])
    }
}

contact :: proc(e: Event) -> (c: view.Contact(2)) {
    if e.kind == .Lobbed || e.kind == .Landed {
        c.kind = e.kind == .Landed ? .Hit : .Motion
        c.subject = view.contact_point(body(.Lob, int(e.slot), e.key), e.position)
        c.retires = e.kind == .Landed
    }

    return
}
