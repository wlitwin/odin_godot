package replay_scrapyard

import r "godot:replay"
import view "godot:replay/view"
import game "../shared/game"
import views "views"

// Route occurrence identity; the authored runner and weapon scenes own visuals.
runner_effect :: proc(self: ^ReplayScrapyard, change: view.Change(game.Net_Event)) {
    if change.occurrence.value.kind != .Gameplay {
        return
    }

    event := change.occurrence.value.value

    if event.seat == r.NO_SEAT {
        return
    }

    if change.occurrence.id.key == game.TURRET_SHOT_KEY {
        return
    }

    if event.kind != .Shot && event.kind != .Hurt {
        return
    }

    views.runner_view_cue(
        self.rigs[event.seat],
        event.kind == .Shot,
        change.kind,
        change.occurrence.id,
        event.generation,
    )
}
