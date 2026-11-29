#+build windows
package core

import "core:fmt"
import "core:os"
import "core:unicode/utf16"
import win32 "core:sys/windows"

@(private)
reload_run_command_hidden :: proc(command: string) -> i32 {
    // Preserve the existing CMD syntax: &&, > and 2>&1.
    command_line := fmt.aprintf(`cmd.exe /D /S /C "%s"`, command)
    defer delete(command_line)

    // CreateProcessW requires a mutable, null-terminated UTF-16 command line.
    wide := make([]u16, len(command_line) + 1, context.temp_allocator)
    n := utf16.encode_string(wide, command_line)
    wide[n] = 0

    startup := win32.STARTUPINFOW {
        cb          = size_of(win32.STARTUPINFOW),
        dwFlags     = win32.STARTF_USESHOWWINDOW,
        wShowWindow = u16(win32.SW_HIDE),
    }

    process_info: win32.PROCESS_INFORMATION

    created := win32.CreateProcessW(
        nil,
        cstring16(raw_data(wide)),
        nil,
        nil,
        false,
        win32.CREATE_NEW_CONSOLE,
        nil,
        nil,
        &startup,
        &process_info,
    )

    if !created {
        err := win32.GetLastError()
        os.write_string(os.stderr, fmt.tprintf("odin_godot: CreateProcessW failed: %d\n", err))
        return -1
    }

    _ = win32.CloseHandle(process_info.hThread)
    defer _ = win32.CloseHandle(process_info.hProcess)

    wait_result := win32.WaitForSingleObject(process_info.hProcess, win32.INFINITE)

    if wait_result != win32.WAIT_OBJECT_0 {
        err := win32.GetLastError()
        os.write_string(os.stderr, fmt.tprintf("odin_godot: process wait failed: %d\n", err))
        return -1
    }

    exit_code: win32.DWORD

    if !win32.GetExitCodeProcess(process_info.hProcess, &exit_code) {
        err := win32.GetLastError()
        os.write_string(os.stderr, fmt.tprintf("odin_godot: GetExitCodeProcess failed: %d\n", err))
        return -1
    }

    return i32(exit_code)
}
