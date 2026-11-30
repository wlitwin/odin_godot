package launch_params_test

import "core:testing"
import gd "godot:godot"

@(test)
cmdline_find_reads_both_forms_and_whole_names :: proc(t: ^testing.T) {
    args := []string{"--role=host", "--port", "4711", "--portal=9", "--name", "Two words"}
    role, has_role := gd.cmdline_find(args, "role")
    testing.expect(t, has_role)
    testing.expect_value(t, role, "host")
    port, has_port := gd.cmdline_find(args, "port")
    testing.expect(t, has_port)
    testing.expect_value(t, port, "4711")
    portal, _ := gd.cmdline_find(args, "portal")
    testing.expect_value(t, portal, "9")
    name, _ := gd.cmdline_find(args, "name")
    testing.expect_value(t, name, "Two words")
    _, has_por := gd.cmdline_find(args, "por")
    testing.expect(t, !has_por)
    _, has_missing := gd.cmdline_find(args, "missing")
    testing.expect(t, !has_missing)
    _, has_empty_key := gd.cmdline_find([]string{"--", "--=x"}, "")
    testing.expect(t, !has_empty_key)
}

@(test)
cmdline_find_last_occurrence_wins_and_separators_are_not_values :: proc(t: ^testing.T) {
    // The run-instances dialog joins shared and per-instance arguments, so a
    // later per-instance value overrides a shared one and a second `--` can
    // appear inside the user arguments.
    args := []string{"--port=4000", "--", "--role", "--", "--port=4001", "--flag"}
    port, _ := gd.cmdline_find(args, "port")
    testing.expect_value(t, port, "4001")
    role, has_role := gd.cmdline_find(args, "role")
    testing.expect(t, has_role)
    testing.expect_value(t, role, "")
    flag, has_flag := gd.cmdline_find(args, "flag")
    testing.expect(t, has_flag)
    testing.expect_value(t, flag, "")
    eq, _ := gd.cmdline_find([]string{"--url=ws://h/rtc?a=b", "--neg", "-5"}, "url")
    testing.expect_value(t, eq, "ws://h/rtc?a=b")
    neg, _ := gd.cmdline_find([]string{"--url=ws://h/rtc?a=b", "--neg", "-5"}, "neg")
    testing.expect_value(t, neg, "-5")
}
