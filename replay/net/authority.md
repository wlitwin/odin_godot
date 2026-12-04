# Recorded authority observations

Use `Model.authority` when gameplay must react to a change in the authorized
runner's local player seat, such as transferring an item carried by a departed
host. The runner records its local seat as simulation input, and the game's
policy applies that observation during a step:

```odin
authority = {id = 1, apply = observe_authority}
```

The server records `Authority_Observation{known=true, seat=...}` in each
`Batch`, numbering the host's seat from 1 like the rest of the batch; 0
identifies a dedicated authority with no local player. `apply` receives that
seat as an `r.Seat`, or `r.NO_SEAT` for a dedicated authority. The
policy runs after fresh-player resets and before the ordinary model step, under
the same commit gate and rollback transaction. It may change state and emit game
events, or abort the entire tick. The policy's nonzero identifier participates in
the negotiated model/checkpoint contract; change it when its semantics change.

Store the previous observed authority in game state when the rule depends on
a transition. The callback can then compare recorded observations without
querying the process's live role. Repeated observations leave the result
unchanged, and correction restores the prior identity with the rest of the
world. Cavecrawl uses this to adopt a departed host's carried relic while
preserving avatars' returning player identities.

Clients record an unknown observation and do not predict authority-policy calls.
They receive the resulting world through authority snapshots and gameplay
occurrences through facts. Gameplay packets expose no client-supplied authority observation. An
unknown observation must have seat number zero; known observations require an enabled
policy and an in-range seat. Recording preflight checks these rules before any
simulation. Other simulation inputs continue predicting normally.

## Recovery and compatibility

`server_restore` retains the exact checkpoint frame. On the first subsequent
committed tick, the server records its newly authorized local seat. No hidden
checkpoint edit or unrecorded gameplay callback runs during restore. A checkpoint
captured before that first tick still contains the old game-state observation and
the current host seat in its existing header; another restore therefore does not
lose a pending identity transition. The game decides how a dedicated successor or
an initially unknown authority affects its entities.

Existing gameplay packet and checkpoint envelope formats are unchanged. Models
with the policy disabled retain their previous negotiated contract. An enabled
policy has a distinct contract, and games adding observation fields to their
worlds must explicitly convert their old state schemas.

`Batch` is also the diagnostic recording input type. Its fingerprint includes
authority observations. Normal decode rejects other schemas; any offline
migration must preserve the source's known/unknown observations and verify the
copied expected frames/events under its target model. See
[recording schema changes](recording.md#recording-schema-changes).

This observation identifies the runner's local player seat. It does not represent
all shared-authority object ownership, grant permission to host, or replace the
lease/coordinator checks that authorize a runner to commit.
