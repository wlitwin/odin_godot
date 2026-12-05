package cave

import view "godot:replay/view"

Body_Kind :: enum {
    Player,
    Dweller,
    Rock,
}

BODY_SIZES :: [Body_Kind]int {
    .Player  = SEATS,
    .Dweller = 16,
    .Rock    = 64,
}
BODY_COUNT :: SEATS + 16 + 64

body :: proc(kind: Body_Kind, index: int, life: u64 = 0) -> view.Body_Id {
    return view.body_id(BODY_SIZES, kind, index, life)
}

CONTACTS :: view.Contact_Model(World, Event, 2, BODY_COUNT){contact_bodies, read_contact}

read_contact :: proc(e: Event) -> view.Contact(2) {
    return e.contact
}

contact_group :: proc(w: ^World) -> u64 {
    return u64(w.seed) << 8 | u64(w.depth)
}

player_life :: proc(p: Player) -> u64 {
    // Death keeps the final body in place. Respawn starts a new path.
    return u64(p.deaths - (p.hp <= 0 && p.deaths > 0 ? 1 : 0)) + 1
}

contact_bodies :: proc(w: ^World, out: ^view.Contact_Bodies(2, BODY_COUNT)) {
    out.group = contact_group(w)

    for p, i in w.players {
        view.contact_body(out, body(.Player, i, player_life(p)), p.position, visible = p.connected)
    }

    for p, i in w.dwellers.values {
        view.contact_body(
            out,
            body(.Dweller, i, u64(w.dwellers.generations[i])),
            p.position,
            visible = w.dwellers.alive[i],
        )
    }

    for p, i in w.rocks.values {
        view.contact_body(out, body(.Rock, i, u64(w.rocks.generations[i])), p.position, visible = w.rocks.alive[i])
    }
}
