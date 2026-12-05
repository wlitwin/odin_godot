package replay_scrapyard

import gd "godot:godot"
import telemetry "godot:replay/telemetry"

connect_lobby_controls :: proc(self: ^ReplayScrapyard) {
    buttons := [10]string {
        "UI/Lobby/Scroll/Layout/Doors/Solo",
        "UI/Lobby/Scroll/Layout/Doors/Host",
        "UI/Lobby/Scroll/Layout/Doors/Join",
        "UI/Lobby/Scroll/Layout/Doors/Watch",
        "UI/Lobby/Scroll/Layout/Picks/Look",
        "UI/Lobby/Scroll/Layout/Picks/Iron",
        "UI/Lobby/Scroll/Layout/Actions/Ready",
        "UI/Lobby/Scroll/Layout/Actions/Start",
        "UI/Lobby/Scroll/Layout/Abilities/Left",
        "UI/Lobby/Scroll/Layout/Abilities/Right",
    }
    methods := [10]string {
        "on_solo",
        "on_host",
        "on_join",
        "on_watch",
        "on_look",
        "on_iron",
        "on_ready",
        "on_start",
        "on_ability0",
        "on_ability1",
    }

    for path, i in buttons {
        gd.connect_to(gd.get_node(self.owner, path), "pressed", self.owner, methods[i])
    }
}

initialize_scene_components :: proc(self: ^ReplayScrapyard) -> bool {
    if !textures_load(&self.textures) {
        fail(self, "textures")
        return false
    }

    if !telemetry.init(&self.diagnostics) {
        fail(self, "diagnostics")
        return false
    }

    if !social_ready(self) {
        fail(self, "communications")
        return false
    }

    if !feedback_init(self) {
        fail(self, "feedback pool")
        return false
    }

    if self.hud == nil {
        fail(self, "combat HUD")
        return false
    }

    if self.transitions == nil {
        fail(self, "transition UI")
        return false
    }

    if !runner_scenes_init(self) {
        fail(self, "runner scene components")
        return false
    }

    if !combat_bridge_init(self) {
        fail(self, "combat bridge")
        return false
    }

    if !turret_bridge_init(self) {
        fail(self, "turret bridge")
        return false
    }

    combat_rigs_make(self)

    if !spray_open(self) {
        fail(self, "asset service")
        return false
    }

    return true
}
