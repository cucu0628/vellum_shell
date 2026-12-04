-- Vellum Shell session services. Installed as ~/.config/hypr/autostart.lua.
hl.on("hyprland.start", function()
    local home = os.getenv("HOME")
    -- One command, so the order holds: first the optional handoff from a
    -- Plasma session (~/.local/bin/session-theme-handoff, when present), then
    -- the session environment for systemd/D-Bus services (portals, the
    -- backend), then the optional hyprland-session.target user unit.
    hl.exec_cmd(table.concat({
        [[handoff="$HOME/.local/bin/session-theme-handoff"; [ -x "$handoff" ] && "$handoff" hyprland;]],
        [[dbus-update-activation-environment --systemd --all;]],
        [[systemctl --user cat hyprland-session.target >/dev/null 2>&1 && systemctl --user start hyprland-session.target]],
    }, " "))
    -- shell-start also restarts the backend (vellum-shelld) with the session's
    -- variables.
    hl.exec_cmd(home .. "/.config/quickshell/vellum_shell/scripts/shell-start")
    -- NetworkManager password prompts (Wi-Fi, 802.1X, PPPoE) come from the
    -- shell itself. Only VPN plugins with their own password dialog (OpenVPN,
    -- OpenConnect) still need nm-applet; uncomment it if you use one:
    -- hl.exec_cmd("nm-applet --indicator")
end)
