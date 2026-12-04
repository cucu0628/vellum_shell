-- Vellum Shell compositor defaults. Installed as ~/.config/hypr/defaults.lua.
-- Loaded after Hyprland's example config and before vellum_tuning.lua, so
-- whatever you change in Vellum Settings (gaps, rounding, blur, ...) wins.

-- The keyboard layout follows the system one (`localectl set-x11-keymap`), so
-- the same file works on any machine. Without one, the example's "us" stays.
local function system_layout()
    for _, path in ipairs({ "/etc/X11/xorg.conf.d/00-keyboard.conf", "/etc/vconsole.conf" }) do
        local file = io.open(path, "r")
        if file then
            local text = file:read("*a")
            file:close()
            local layout = text:match('Option%s+"XkbLayout"%s+"([^"]+)"') or text:match("XKBLAYOUT=([%w,_-]+)")
            if layout then
                return layout
            end
        end
    end
    return nil
end

hl.config({
    input = {
        kb_layout = system_layout(),
        numlock_by_default = true,
        follow_mouse = 1,
        touchpad = {
            tap_to_click = true,
            natural_scroll = true,
        },
    },
    general = {
        gaps_in = 5,
        gaps_out = 5,
        border_size = 2,
        layout = "dwindle",
    },
    decoration = {
        rounding = 12,
        active_opacity = 1.0,
        inactive_opacity = 1.0,
        shadow = {
            enabled = false,
            range = 30,
            render_power = 4,
            offset = "0 5",
            color = "rgba(00000070)",
        },
        blur = {
            enabled = true,
            size = 7,
            special = true,
        },
    },
    misc = {
        disable_hyprland_logo = true,
        disable_splash_rendering = true,
    },
    dwindle = {
        preserve_split = true,
    },
    master = {
        mfact = 0.5,
    },
})

hl.animation({ leaf = "windowsIn", enabled = true, speed = 2, bezier = "default" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 2, bezier = "default" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 2, bezier = "default" })
hl.animation({ leaf = "specialWorkspace", enabled = true, speed = 3, bezier = "default", style = "slidevert" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 3, bezier = "default" })
hl.animation({ leaf = "fade", enabled = true, speed = 2, bezier = "default" })
hl.animation({ leaf = "border", enabled = true, speed = 2, bezier = "default" })

-- Qt apps take the Vellum palette through qt6ct (the backend writes
-- ~/.config/qt6ct/colors/vellum.conf). Only when the qt6ct plugin exists, so a
-- missing plugin does not leave Qt apps without a platform theme.
for _, dir in ipairs({ "/usr/lib64/qt6/plugins", "/usr/lib/qt6/plugins", "/usr/lib/x86_64-linux-gnu/qt6/plugins" }) do
    local plugin = io.open(dir .. "/platformthemes/libqt6ct.so", "r")
    if plugin then
        plugin:close()
        hl.env("QT_QPA_PLATFORMTHEME", "qt6ct")
        break
    end
end
