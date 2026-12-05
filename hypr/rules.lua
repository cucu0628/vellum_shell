-- Vellum Shell window and layer rules. Installed as ~/.config/hypr/rules.lua.
-- Rules for apps that are not installed simply never match.

-- Tiled tools and settings windows.
hl.window_rule({ match = { class = "^(org\\.wezfurlong\\.wezterm)$" }, tile = true })
hl.window_rule({ match = { class = "^(org\\.gnome\\.)" }, rounding = 12 })
hl.window_rule({ match = { class = "^(gnome-control-center)$" }, tile = true })
hl.window_rule({ match = { class = "^(pavucontrol)$" }, tile = true })
hl.window_rule({ match = { class = "^(nm-connection-editor)$" }, tile = true })

-- Small utilities float.
hl.window_rule({ match = { class = "^(org\\.gnome\\.Calculator)$" }, float = true })
hl.window_rule({ match = { class = "^(gnome-calculator)$" }, float = true })
hl.window_rule({ match = { class = "^(galculator)$" }, float = true })
hl.window_rule({ match = { class = "^(blueman-manager)$" }, float = true })
hl.window_rule({ match = { class = "^(org\\.gnome\\.Nautilus)$" }, float = true, size = { 950, 600 } })
hl.window_rule({ match = { class = "^(xdg-desktop-portal)$" }, float = true })
hl.window_rule({ match = { class = "^(snip)$" }, float = true, size = { 960, 640 } })
hl.window_rule({ match = { class = "^(firefox)$", title = "^(Picture-in-Picture)$" }, float = true })
hl.window_rule({ match = { class = "^(zoom)$" }, float = true })

-- Terminal and editor opacity.
hl.window_rule({ match = { class = "kitty" }, opacity = "0.95 override 0.88 override" })
hl.window_rule({ match = { class = "com.microsoft.VSCode" }, opacity = "0.95 override 0.93 override" })
-- VS Code debug console (a kitty window titled "VS Code Debug").
hl.window_rule({
    match = { class = "^(kitty)$", title = "^(VS Code Debug)$" },
    float = true,
    center = true,
    size = { 1000, 600 },
})

-- Steam: floating client, toasts that do not steal focus, no idle while a game
-- runs fullscreen.
hl.window_rule({
    match = { class = "^(steam)$", title = "^(notificationtoasts)" },
    no_initial_focus = true,
    pin = true,
})
hl.window_rule({ match = { class = "^(steam)$" }, float = true, idle_inhibit = "fullscreen" })
hl.window_rule({ match = { class = "^(steam)$", title = "^(Steam)$" }, center = true, size = { 1100, 700 } })
hl.window_rule({ match = { class = "^(steam)$", title = "^(Friends List)$" }, size = { 460, 800 } })

-- Epic Games Launcher (Wine), the same way as Steam.
hl.window_rule({ match = { class = "^(EpicGamesLauncher)$" }, float = true, idle_inhibit = "fullscreen" })
hl.window_rule({
    match = { class = "^(EpicGamesLauncher)$", title = "^(Epic Games Launcher)$" },
    center = true,
    size = { 1300, 800 },
})
-- Its notification is a large transparent window with the toast at the bottom:
-- no frame, bottom right corner.
hl.window_rule({
    match = { class = "^(EpicGamesLauncher)$", title = "^(Notifications)$" },
    decorate = false,
    border_size = 0,
    no_shadow = true,
    no_blur = true,
    no_initial_focus = true,
    pin = true,
    move = "(monitor_w-window_w-10) (monitor_h-window_h-10)",
})

-- The bar uses the plain `quickshell` namespace; it has its own entrance, so
-- Hyprland's layer fade stays off. The popups are covered by vellum_tuning.lua.
hl.layer_rule({ match = { namespace = "^(quickshell)$" }, no_anim = true })
