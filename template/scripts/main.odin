//gd:extends Node
package game_scripts

import gd "godot:godot"

Main :: struct {
    // The first field must be the Godot owner handle.
    owner: gd.Node,
}

main_ready :: proc(self: ^Main) {
    gd.print("Hello from Odin-Godot!")
}
