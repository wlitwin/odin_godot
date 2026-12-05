package kit_save

// The persistent identity helper. In kit/session's identity model (see its header)
// a player is a reconnect token: a random u64 secret that the client generates once
// and keeps forever. Reconnects, resumed saves and reclaimed stats and entities all
// depend on presenting the same token again. This file is the "generates once and
// keeps" half, so that no game has to write the generate, hash and store sequence
// itself (or forget to store it, which would lose every player's identity at quit).

import gd "godot:godot"
import "core:time"

// Load the 8-byte token from `path`, or generate one and store it there. Keep the
// file and you keep the identity: pass the result to session_client_start on every
// run. (Tests and shared machines that need to choose an identity can bypass this
// with their own token source; see cavecrawl's CAVE_TOKEN environment override.)
persistent_token :: proc(path: string) -> u64 {
    if bytes, ok := read_file(path, context.temp_allocator); ok && len(bytes) == 8 {
        return (cast(^u64)raw_data(bytes))^
    }

    // First run: generate from the engine clock. core:time is frozen inside the wasm
    // module (the same freeze that netgd's clock swap exists for), and a frozen clock
    // would give every new web player the same token, so the next joiner would
    // legitimately take over the first player's seat. core:time is also mixed in for
    // extra entropy on native builds (a harmless constant on web), and the result is
    // scrambled (a golden-ratio multiply) so near-simultaneous first launches do not
    // collide on the low bits. Cryptographic strength is not the goal; the token only
    // has to be unguessable by the other players in a friendly session (see
    // docs/kit/timelines.md, "Authority is not the same as security").
    usec := u64(gd.time_get_ticks_usec(gd.singleton_time()))
    token := (usec ~ u64(time.tick_now()._nsec)) * 0x9E3779B97F4A7C15
    bits := token
    _ = write_file(path, (cast([^]u8)&bits)[:8])
    return token
}

// The whole identity decision in one call. Every game wrote this same sequence by
// hand, and one of them shipped the mistake that `per_instance` addresses:
//
//   1. If `env` is set (test harnesses, or shared machines choosing who they are),
//      the token is an fnv64a hash of the environment value, so it is stable for a
//      given string.
//   2. Otherwise the token stored in the file at `path`, which is the durable
//      identity that reconnects, resumed saves and host succession reclaim.
//   3. `per_instance` mixes in the process id. The mistake it addresses: instances
//      on the same machine share user://, so two launches of the same build share a
//      token, and since the token is the identity, the second joiner legitimately
//      takes over the first one's seat through the crashed-socket reconnect path,
//      leaving a ghost that cannot chat or act. Turn this on for games with nothing
//      to reclaim across launches (party games, score-only sessions); keep it off
//      when saves or succession matter, and give same-machine testers distinct
//      environment tokens instead.
Token_Options :: struct {
    env:          string, // env var naming an explicit token ("" = skip)
    path:         string, // user:// file for the persisted token
    per_instance: bool, // mix in the process id (see above; a deliberate trade-off)
}

token :: proc(opts: Token_Options, pid := u64(0)) -> u64 {
    if opts.env != "" {
        if v := gd.env_string(opts.env); v != "" {
            return token_from_text(v)
        }
    }

    base := persistent_token(opts.path)

    if opts.per_instance {
        p := pid != 0 ? pid : u64(gd.os_get_process_id(gd.singleton_os()))
        both: [16]u8
        (cast(^u64)&both[0])^ = base
        (cast(^u64)&both[8])^ = p
        return fnv64a(both[:])
    }

    return base
}

// The token an explicit text value names: the same text always gives the same
// player, whichever source supplied it (environment variable, command line).
token_from_text :: proc(text: string) -> u64 {
    return fnv64a(transmute([]u8)text)
}

@(private = "file")
fnv64a :: proc(data: []u8) -> u64 {
    h := u64(1469598103934665603)

    for c in data {
        h = (h ~ u64(c)) * 1099511628211
    }

    return h
}
