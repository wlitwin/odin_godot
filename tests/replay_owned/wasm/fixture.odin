package owned_wasm

import r "godot:replay"
import owned "godot:replay/owned"
import schema "godot:replay/schema"

@(require) instantiate :: proc() {
    s: owned.State(owned.Pose3)
    rules := owned.Rules(owned.Pose3) {
        valid = proc(user: rawptr, value: owned.Pose3) -> bool {
            return owned.pose3_valid(value, {{-100, -100, -100}, {100, 100, 100}, 100, 20})
        },
    }
    owned.init(&s, {1, 0, 1}, 1, 0, 1, owned.Pose3{rotation = {0, 0, 0, 1}}, rules)
    owned.offer(&s, 2, 1, 20)
    driver: owned.Driver
    choice := owned.drive(&driver, s, 2, 1, 1, true)
    sample, _ := owned.capture(&driver, choice.baseline)
    owned.accept(&s, 2, sample, 2, rules)
    owned.drive(&driver, s, 2, 1, 2, true)
    claim, _ := owned.capture_context(&driver, s.value)
    owned.read_context(&s, 2, claim, 2, rules)
    owned.bind_epoch(&s, 2, 3)
    owned.valid(s, rules)
    owned.sample_valid(sample, rules)
    codec: schema.Schema
    schema.init(&codec, r.Frame(owned.State(owned.Pose3)))
    schema.destroy(&codec)
}
