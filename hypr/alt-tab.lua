-- Alt+Tab ablakváltó (Hyprland 0.57 Lua). Telepítve: ~/.config/hypr/alt-tab.lua
--
-- Windows-szerűen működik, de csak az aktuális munkaterület ablakai között:
--   * Alt+Tab egyszer megnyomva: az előzőleg használt ablakra ugrik
--     (ismét megnyomva visszavált, így két ablak között lehet ugrálni).
--   * Altot nyomva tartva a Tab többszöri nyomása tovább lép a
--     "legutóbb használt" sorrendben; Alt+Shift+Tab visszafelé lép.
-- Ha a special munkaterület (SUPER+S "magic") egyik ablaka van fókuszban,
-- akkor annak az ablakai között vált.

local state = {
	list = nil, -- a váltás elején rögzített ablakcímek, legutóbb használt elöl
	idx = 0,
	last = nil, -- az ablak, amire legutóbb mi váltottunk
	timer = nil,
}

local function snapshot(active)
	-- Csak az aktuális munkaterület ablakai: az aktív ablaké, vagy ha nincs
	-- fókuszban ablak, a monitor aktív munkaterülete.
	local ws = (active and active.workspace) or hl.get_active_workspace()
	if not ws then
		return {}
	end
	local wins = {}
	for _, w in ipairs(hl.get_windows()) do
		if w.mapped and not w.hidden and w.workspace and w.workspace.id == ws.id then
			wins[#wins + 1] = w
		end
	end
	table.sort(wins, function(a, b)
		return a.focus_history_id < b.focus_history_id
	end)
	local list = {}
	for i, w in ipairs(wins) do
		list[i] = w.address
	end
	return list
end

-- Az Alt felengedését figyeli: utána a következő Alt+Tab újra az elejéről indul.
local function watch_alt()
	if state.timer then
		state.timer:set_enabled(true)
		return
	end
	state.timer = hl.timer(function()
		if not hl.is_key_down("Alt_L") then
			state.list = nil
			state.timer:set_enabled(false)
		end
	end, { timeout = 50, type = "repeat" })
end

local function step(dir)
	local active = hl.get_active_window()
	-- Új váltás indul, ha nincs folyamatban, vagy közben máshová került a fókusz.
	if not state.list or not active or active.address ~= state.last then
		state.list = snapshot(active)
		state.idx = (active and state.list[1] == active.address) and 1 or 0
	end

	local n = #state.list
	if n == 0 or (n == 1 and state.idx == 1) then
		return
	end
	if state.idx == 0 and dir < 0 then
		state.idx = 1
	end
	state.idx = ((state.idx - 1 + dir) % n) + 1

	local addr = state.list[state.idx]
	hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))
	local w = hl.get_active_window()
	if w and w.floating then
		hl.dispatch(hl.dsp.window.bring_to_top())
	end
	state.last = addr
	watch_alt()
end

hl.unbind("ALT + TAB")
hl.unbind("ALT + SHIFT + TAB")
hl.bind("ALT + TAB", function() step(1) end, { description = "Alt+Tab: next window" })
hl.bind("ALT + SHIFT + TAB", function() step(-1) end, { description = "Alt+Shift+Tab: previous window" })
