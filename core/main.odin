package core

import "godot:gdext"
import "godot:godot"
import "core:sync"
import bg "godot:box3d/godot"

// GDExtension entry point. Referenced as `entry_symbol` in odin_godot.gdextension.
@(export)
odin_godot_init :: proc "c" (
    get_proc_address: gdext.ExtensionInterfaceGetProcAddress,
    library: gdext.ExtensionClassLibraryPtr,
    initialization: ^gdext.Initialization,
) -> bool {
    gdext.init(library, get_proc_address)
    godot.init()

    // WEB: run the Odin `@(init)` chain ourselves (a SIDE_MODULE has no CRT/entry
    // point to do it). This fires every linked-in script's `@(init) rt.register(...)`
    // self-registration. No-op on native (the scripts dll boots itself). See web.odin.
    web_startup()

    // Saved so we can forward the GDExtension interface to the scripts dll's boot
    // (it has its own copy of the gdext/godot globals — see core/scripts.odin).
    saved_get_proc_address = get_proc_address

    initialization.initialize = initialize_odin_module
    initialization.deinitialize = uninitialize_odin_module
    initialization.user_data = nil
    initialization.minimum_initialization_level = .Scene

    return true
}

initialize_odin_module :: proc "c" (user_data: rawptr, level: gdext.InitializationLevel) {
    context = gdext.godot_context()

    // `.Editor`-only: the export pipeline. Reached in the editor (incl. headless
    // `--export-*`), never in an exported game. See core/export_plugin.odin. Excluded
    // from WEB (there is no editor/export pipeline in the browser).
    when !WEB {
        if level == .Editor {
            odin_export_register()
            editor_main_loop_register()
            return
        }
    }

    if level != .Scene {
        return
    }

    when WEB {
        script_lifecycle_engine_thread = godot.os_get_main_thread_id(godot.singleton_os())
        _ = godot.os_get_thread_caller_id(godot.singleton_os()) // resolve on the main thread
    } else {
        script_lifecycle_thread = sync.current_thread_id()
    }

    // Fatal-signal crash reporter (core/crash.odin; no-op stub on Windows). Installed
    // at .Scene init, which runs in BOTH the editor and the game — the install gates
    // itself to the GAME (engine_is_editor_hint false), so the editor's own crash
    // behavior is never altered. Godot's crash handler went in during main setup,
    // before this, so we chain to it. Not applicable on web (no signals in wasm).
    when !WEB {
        crash_reporter_install()
    }

    // Register the GDExtension classes first (OdinScript is constructed by the
    // language + loader), then register the language with the engine and install
    // the resource-format loader.
    odin_script_register()
    odin_language_register()
    odin_loader_register()
    odin_saver_register()
    ui_bindings_register()

    // Load the compiled scripts dll, boot its gdext/godot globals, and index the
    // classes it self-registered. After this, OdinScript instances can dispatch.
    odin_scripts_load()
}

uninitialize_odin_module :: proc "c" (user_data: rawptr, level: gdext.InitializationLevel) {
    context = gdext.godot_context()

    when !WEB {
        if level == .Editor {
            odin_export_unregister()
            unregister_extension_classes(.Editor)
            return
        }
    }

    if level != .Scene {
        return
    }

    // Reverse registration order so no service retains another extension object while
    // its class is being removed.
    odin_saver_unregister()
    odin_loader_unregister()
    odin_language_unregister()
    // Unregister EVERY ClassDB class this level registered (script/language/loader/
    // saver/highlighter). Godot never does this for an extension, and stale entries
    // are walked by the editor's deferred doc generation AFTER extension shutdown
    // during Main::cleanup — a guaranteed `--import` exit crash. See common.odin.
    unregister_extension_classes(.Scene)
    ui_bindings_unregister()

    when WEB {
        had_backend := box3d_web_image.alive

        if status := managed_callable_shutdown(); status != bg.OK {
            godot.print_str("ODIN_MANAGED_CALLABLE_SHUTDOWN_NOT_EMPTY web callbacks must be closed")
        } else if status := box3d_host_shutdown(); status != bg.OK {
            godot.print_str("ODIN_BOX3D_SHUTDOWN_NOT_EMPTY web physics owners must be closed")
        } else {
            web_temporary_shutdown()

            if had_backend {
                godot.print_str("ODIN_BOX3D_WEB_SHUTDOWN_OK")
            }
        }
    } else {
        // The host refuses to force-release retained producer/native owners.
        // Current script images may still hold ordinary loader references.
        if status := managed_callable_shutdown(); status != bg.OK {
            gdext_print(
                "ODIN_MANAGED_CALLABLE_SHUTDOWN_NOT_EMPTY",
                "managed callbacks must be closed before extension shutdown",
            )
        } else if status := box3d_host_shutdown(); status != bg.OK {
            gdext_print("ODIN_BOX3D_SHUTDOWN_NOT_EMPTY", "physics owners must be released before extension shutdown")
        }
    }
}
