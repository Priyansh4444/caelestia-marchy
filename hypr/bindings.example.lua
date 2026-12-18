-- Zero-fork Hyprland global shortcuts for Caelestia (~0.05 ms; no subprocess spawn).
-- Add to ~/.config/hypr/bindings.lua and validate with: hyprctl reload && hyprctl configerrors

hl.unbind("SUPER + SPACE")
hl.unbind("SUPER + N")
hl.unbind("SUPER + I")
hl.bind("SUPER + SPACE", hl.dsp.global("caelestia:launcherToggle"))
hl.bind("SUPER + N", hl.dsp.global("caelestia:launcherToggle"))
hl.bind("SUPER + I", hl.dsp.global("caelestia:utilities"))

-- Other available zero-fork global shortcuts registered by daemons/Shortcuts.qml:
--   caelestia:dashboard   caelestia:sidebar   caelestia:session
--   caelestia:nexus       caelestia:showall   caelestia:lock / unlock
--   caelestia:clearNotifs caelestia:toggleDnd caelestia:brightnessUp / Down
--
-- For scripts/CLI automation, use ~/.local/bin/qs-fast-ipc (~1.16 ms vs ~21 ms `qs`):
--   qs-fast-ipc drawers toggle launcher
--   qs-fast-ipc drawers isOpen launcher
--   qs-fast-ipc brightness get
