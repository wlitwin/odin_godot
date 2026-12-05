//gd:extends Node
//gd:class LaunchProbe
package launch_args

// Prints the launch settings this process was started with, then quits.
// run.sh launches the project's main scene with different environment
// variables and command-line arguments and compares the printed lines.

import "core:fmt"
import gd "godot:godot"
import kboot "godot:kit/boot"
import "godot:launch"
import ksave "godot:kit/save"
import rgd "godot:replay/godot"

LaunchProbe :: struct {
    owner: gd.Node,
}

launch_probe_ready :: proc(self: ^LaunchProbe) {
    // boot_port / boot_name / boot_token read only Boot.env, so an unattached
    // Boot answers the same settings an attached one would.
    boot := kboot.Boot {
        env = "LAUNCH",
    }

    gd.print(fmt.tprintf("LAUNCH_ROLE=%s", gd.launch_param("LAUNCH_ROLE", "role", "none")))
    gd.print(fmt.tprintf("LAUNCH_KIT_ROLE=%v", launch.role("LAUNCH")))
    gd.print(fmt.tprintf("LAUNCH_PORT=%d", kboot.boot_port(&boot, 1)))
    name := kboot.boot_name(&boot, "nobody")
    gd.print(fmt.tprintf("LAUNCH_NAME=%s", name))
    gd.print(fmt.tprintf("LAUNCH_NAME_LEN=%d", len(name)))

    // Tokens only when one is given: the persisted fallback would write a
    // token file into this project's user:// directory.
    if gd.launch_param("LAUNCH_TOKEN", "token") != "" {
        gd.print(fmt.tprintf("LAUNCH_TOKEN=%x", kboot.boot_token(&boot)))
    }

    if gd.env_string("LAUNCH_TOKEN") != "" {
        token := ksave.token({env = "LAUNCH_TOKEN", path = "user://launch_args_token"})
        gd.print(fmt.tprintf("LAUNCH_KSAVE_TOKEN=%x", token))
    }

    // The link-simulation settings as Kit's boot_attach and a Replay game read
    // them, and the signaling server's URL in both frameworks.
    kit := launch.link("LAUNCH", kboot.LINK_SETTINGS, "Kit")
    gd.print(
        fmt.tprintf(
            "LAUNCH_KIT_LINK=latency=%d jitter=%d loss=%.2f burst=%d bandwidth=%d",
            kit.latency_ms,
            kit.jitter_ms,
            kit.loss_percent,
            kit.burst,
            kit.bandwidth,
        ),
    )
    replay := rgd.settings_link(rgd.SESSION_OPTIONS, "LAUNCH")
    gd.print(
        fmt.tprintf(
            "LAUNCH_REPLAY_LINK=latency_ms=%d jitter_ms=%d loss_permyriad=%d duplicate_permyriad=%d",
            replay.latency_ms,
            replay.jitter_ms,
            replay.loss_permyriad,
            replay.duplicate_permyriad,
        ),
    )
    gd.print(fmt.tprintf("LAUNCH_KIT_SIGNALING=%s", kboot.boot_signaling(&boot)))
    options, _ := rgd.settings_options(nil, "LAUNCH")
    gd.print(fmt.tprintf("LAUNCH_REPLAY_SIGNALING=%s", options.rtc.url))

    gd.print("LAUNCH_PROBE_DONE")
    gd.scene_tree_quit(gd.get_tree(self.owner), 0)
}
