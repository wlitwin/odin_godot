package play

// play/channel is a hold-to-progress block: a channel that the owner fills by
// holding an action, that every screen watches fill, and that the host honors when
// the owner claims it. Revives, capture points, cast bars, opening a heavy chest,
// hacking and defusing all have this shape.
//
//   Runner :: struct {
//       owner:  gd.Node2d,
//       net_id: knet.Net_Id,
//       rev:    play.Channel,   // -> the entity gets `runner_rev_claim`
//   }
//
// Authority model: play.Gun and play.Ability are host-authoritative (the host
// writes, and the command is predicted). A channel is owner-authored: `target` and
// `pct` travel on the owner's unreliable stream like position. The owning client
// writes them every frame the action is held, a dropped update is replaced by the
// next one, and every screen (the channeler, the target, onlookers) reads the same
// broadcast to draw the bar. There are no commands while channeling. One plain
// command at the end, the claim, is honored by the host only after it re-checks the
// world.
//
// The block owns the progress accumulator (a float, so a long channel is not
// truncated to a u8), the broadcast fields, the restart when the target changes,
// and the claim's payload. The claimed target travels as a command argument and is
// stored on the host for your hook. The owner stream cannot carry the claim: the
// stream is unreliable, and the owner drops the channel as it claims, so the zeroed
// fields can arrive before the reliable command. The command argument makes the
// claim self-contained.
//
// The rest stays in the game, because a block gates only its own state:
//   * The target search: what the player is channeling on. Range checks, whether the
//     target is valid, and which button holds the channel. You find the target each
//     frame and call `channel_run`, and call `channel_drop` when the hold breaks.
//     The block does not know your geometry.
//   * The host's re-check. Owner-authored progress is trusted data, like position:
//     a modified client can stream pct=255 at once, so the claim's real gates are the
//     world conditions only the host can check (the reviver is alive, the target is
//     still down, the player is in reach). Run them in your command hook (keyed by
//     this command's index), reading `claimed`, and then grant the effect.
//   * The bar: presentation driven by the replicated pct (play.marker fill and
//     follow), which you draw.

Channel :: struct {
    target:  u32 `gd:"owner"`, // net id being channeled on (0 = idle); every screen reads it
    pct:     u8 `gd:"owner"`, // progress 0..255, the bar every screen draws
    acc:     f32, // owner-local progress 0..1 as a float (pct is its broadcast)
    claimed: u32, // host-only: the target the claim carried, for the game hook
}

// channel_run runs on the owner for each frame the action is held. It advances the
// channel on `target`, taking `seconds` to fill. Changing the target restarts the
// progress. Reaching full drops the channel and returns done=true exactly once;
// issue the claim at that point (`<entity>_<field>_claim_cmd(ctx, self, target)`).
// Call it only while the hold is active on a found target, and call channel_drop on
// the frame the hold breaks.
channel_run :: proc(c: ^Channel, target: u32, dt, seconds: f32) -> (done: bool) {
    if target == 0 {
        channel_drop(c)
        return false
    }

    if target != c.target {
        c.acc = 0
    } // the target changed mid-hold: restart on the new target

    c.target = target
    c.acc = seconds > 0 ? min(c.acc + dt / seconds, 1) : 1
    c.pct = u8(c.acc * 255)

    if c.acc >= 1 {
        channel_drop(c)
        return true
    }

    return false
}

// channel_drop is called when the hold breaks (released, walked away, target died)
// or the channel completes. It zeroes the broadcast fields, so every screen's bar
// disappears, and the progress with them.
channel_drop :: proc(c: ^Channel) {
    c.target = 0
    c.pct = 0
    c.acc = 0
}

// channel_claim is the completion: a plain command composed onto the entity, with
// no prediction because the effect is something the host grants and there is
// nothing to run locally. The claimed target travels as a command argument, so the
// claim does not depend on the owner stream arriving first (see the header), and
// is stored in `claimed` for the game's hook, which re-checks the world and grants
// the effect. The body accepts any nonzero claim; the real checks belong to the
// hook, because only the host can check the world.
@(gd_command)
channel_claim :: proc(c: ^Channel, target: u32) -> bool {
    if target == 0 {
        return false
    }

    c.claimed = target
    return true
}

// channel_active reports whether the channel is live, for bars and gates.
// `c.pct` and `c.target` are public; this names the intent.
channel_active :: proc "contextless" (c: ^Channel) -> bool {
    return c.target != 0 && c.pct > 0
}
