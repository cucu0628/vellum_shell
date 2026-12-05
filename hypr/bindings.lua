-- Vellum Shell shortcuts. Installed as ~/.config/hypr/bindings.lua.
-- Loaded after Hyprland's example config: window management keys stay as they
-- are there, this file only adds the shell's panels and takes over the keys
-- the example binds to tools Vellum replaces.
local shell = [[quickshell ipc --path "$HOME/.config/quickshell/vellum_shell/shell.qml" call]]
local scripts = os.getenv("HOME") .. "/.config/quickshell/vellum_shell/scripts"
local vellum = [["$HOME/.local/bin/vellum"]]

local function rebind(keys, cmd, opts)
    hl.unbind(keys)
    hl.bind(keys, hl.dsp.exec_cmd(cmd), opts)
end

local function call(keys, method, description, opts)
    opts = opts or {}
    opts.description = description
    rebind(keys, shell .. " " .. method, opts)
end

-- Panels. SUPER + V replaces the example's float toggle.
call("SUPER + space", "launcher toggle", "Vellum launcher")
call("ALT + space", "launcher toggle", "Vellum launcher")
call("SUPER + V", "clipboard toggle", "Vellum clipboard")
call("SUPER + D", "media toggle", "Vellum dashboard")
call("SUPER + A", "audio toggle", "Vellum audio")
call("SUPER + N", "notifications toggle", "Vellum notifications")
call("SUPER + SHIFT + N", "notifications dnd", "Vellum do not disturb")
call("SUPER + comma", "settings toggle", "Vellum settings")
call("SUPER + X", "power toggle", "Vellum power")
call("SUPER + Y", "style wallpaper", "Vellum wallpaper")
call("SUPER + SHIFT + Y", "style theme", "Vellum theme")
call("SUPER + ALT + L", "lock lock", "Vellum lock screen")

-- System monitor in a floating terminal. SUPER + M replaces the example's
-- exit bind; leave the session from the launcher's power actions instead.
rebind("SUPER + M", scripts .. "/floating-terminal btop", { description = "System monitor (btop)" })
rebind("CTRL + ALT + Delete", scripts .. "/floating-terminal btop", { description = "System monitor (btop)" })

-- Screenshots.
call("Print", "screenshot region", "Region screenshot")
call("CTRL + Print", "screenshot workspace", "Screen screenshot")
call("ALT + Print", "screenshot window", "Window screenshot")

-- Volume goes straight to wpctl (capped at 100%), so the keys keep working
-- when the shell is down; the shell shows the OSD from the PipeWire change.
-- `locked` keeps them working on the lock screen.
rebind("XF86AudioRaiseVolume", "wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 3%+", { locked = true, repeating = true, description = "Volume up" })
rebind("XF86AudioLowerVolume", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 3%-", { locked = true, repeating = true, description = "Volume down" })
rebind("XF86AudioMute", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", { locked = true, description = "Mute output" })
rebind("XF86AudioMicMute", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", { locked = true, description = "Mute microphone" })

-- Media keys go to the shell's active player, so playerctl is not needed.
-- CTRL + volume keys step that player's own (MPRIS) volume.
call("XF86AudioPlay", "media playPause", "Play or pause", { locked = true })
call("XF86AudioPause", "media playPause", "Play or pause", { locked = true })
call("XF86AudioNext", "media next", "Next track", { locked = true })
call("XF86AudioPrev", "media previous", "Previous track", { locked = true })
call("CTRL + XF86AudioRaiseVolume", "media volumeUp", "Music volume up", { locked = true, repeating = true })
call("CTRL + XF86AudioLowerVolume", "media volumeDown", "Music volume down", { locked = true, repeating = true })
-- Some keyboards (Trust) occasionally miss Fn and send plain F3/F2 instead of
-- the volume keys; this way that press still reaches the player, not the app.
call("CTRL + F3", "media volumeUp", "Music volume up", { locked = true, repeating = true })
call("CTRL + F2", "media volumeDown", "Music volume down", { locked = true, repeating = true })

-- Brightness goes through the backend CLI, so it works while the shell restarts.
rebind("XF86MonBrightnessUp", vellum .. [[ call brightness step '{"delta":5}']], { locked = true, repeating = true, description = "Brightness up" })
rebind("XF86MonBrightnessDown", vellum .. [[ call brightness step '{"delta":-5}']], { locked = true, repeating = true, description = "Brightness down" })

-- Superwhisper dictation, only when it is installed. Holding Right Alt
-- (push-to-talk) and Escape (cancel) stay Superwhisper's own shortcuts.
local superwhisper = os.getenv("HOME") .. "/.local/bin/superwhisper"
local superwhisper_bin = io.open(superwhisper, "r")
if superwhisper_bin then
    superwhisper_bin:close()
    rebind("SUPER + Z", superwhisper .. " record", { description = "Superwhisper dictation toggle" })
    rebind("SUPER + SHIFT + Z", superwhisper .. " cancel", { description = "Superwhisper cancel dictation" })
end
