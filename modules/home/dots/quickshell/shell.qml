//@ pragma Env QSG_DISTANCEFIELD_ANTIALIASING=gray
//@ pragma DefaultEnv QSG_RENDER_LOOP=threaded
//@ pragma DefaultEnv QT_WAYLAND_FRAME_CALLBACK_TIMEOUT=0
//@ pragma DefaultEnv QS_DROP_EXPENSIVE_FONTS=1
//@ pragma DefaultEnv QT_QUICK_FLICKABLE_WHEEL_DECELERATION=10000
//@ pragma DefaultEnv QV4_GC_TIMELIMIT=0
//@ pragma AppId arzon-qs

import Quickshell
import "."

// Thin root entry point: pragmas live here while ShellBody loads via module import
// so Qt caches compiled QML bytecode and shaders on disk.
ShellRoot {
    ShellBody {}
}
