local wezterm = require("wezterm")
local act = wezterm.action
local config = wezterm.config_builder()

local function scheme_for_appearance(appearance)
	if appearance and appearance:find("Dark") then
		return "Catppuccin Mocha"
	end
	return "Catppuccin Latte"
end

wezterm.on("window-config-reloaded", function(window, _pane)
	local overrides = window:get_config_overrides() or {}
	local target = scheme_for_appearance(window:get_appearance())
	if overrides.color_scheme ~= target then
		overrides.color_scheme = target
		window:set_config_overrides(overrides)
	end
end)

wezterm.on("edit-scrollback-in-nvim", function(_window, pane)
	local dims = pane:get_dimensions()
	local text = pane:get_lines_as_text(dims.scrollback_rows)
	local handle = io.popen("umask 077 && mktemp /tmp/wezterm-scrollback-XXXXXX.txt")
	if not handle then
		return
	end
	local path = (handle:read("*l") or ""):gsub("%s+$", "")
	handle:close()
	if path == "" then
		return
	end
	local file = io.open(path, "w")
	if not file then
		return
	end
	file:write(text)
	file:flush()
	file:close()

	wezterm.background_child_process({
		"wezterm",
		"start",
		"--always-new-process",
		"--class",
		"dev.elio.scrollback",
		"--",
		"sh",
		"-c",
		'trap "rm -f -- \\"$1\\"" EXIT; exec nvim "+normal! G" -- "$1"',
		"_",
		path,
	})
end)

-- Core Wayland / NVIDIA / IME safety
config.front_end = "OpenGL"
config.enable_wayland = true
config.use_ime = true
config.window_decorations = "NONE"
config.adjust_window_size_when_changing_font_size = false
config.hide_tab_bar_if_only_one_tab = true
config.check_for_updates = false
config.window_close_confirmation = "NeverPrompt"
config.scrollback_lines = 20000
config.enable_kitty_graphics = true

-- Appearance & automatic Light/Dark Catppuccin theme
config.font = wezterm.font("JetBrainsMono Nerd Font")
config.font_size = 12.0
config.window_background_opacity = 0.75
config.window_padding = { left = 10, right = 10, top = 8, bottom = 8 }
config.color_scheme = scheme_for_appearance(wezterm.gui and wezterm.gui.get_appearance() or "Dark")

config.quick_select_patterns = {
	-- Nix store paths
	"/nix/store/[A-Za-z0-9._+-]+",
	-- Unix file paths
	"(?:~|/|\\./|\\.\\./)[A-Za-z0-9._/@~+-]+",
	-- URLs
	"https?://[A-Za-z0-9._~:/?#\\[\\]@!$&'()*+,;=%-]+",
	-- Git SHAs (7-40 hex chars)
	"\\b[0-9a-f]{7,40}\\b",
	-- IPv4 addresses
	"\\b(?:[0-9]{1,3}\\.){3}[0-9]{1,3}\\b",
	-- UUIDs
	"\\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\b",
}

config.keys = {
	-- Copy mode, QuickSelect, Search, Scrollback in Neovim
	{ key = "[", mods = "ALT", action = act.ActivateCopyMode },
	{ key = "X", mods = "CTRL|SHIFT", action = act.ActivateCopyMode },
	{ key = "Space", mods = "CTRL|SHIFT", action = act.QuickSelect },
	{ key = "F", mods = "CTRL|SHIFT", action = act.Search({ CaseInSensitiveString = "" }) },
	{ key = "E", mods = "CTRL|SHIFT", action = act.EmitEvent("edit-scrollback-in-nvim") },
	{ key = "UpArrow", mods = "CTRL|SHIFT", action = act.ScrollToPrompt(-1) },
	{ key = "DownArrow", mods = "CTRL|SHIFT", action = act.ScrollToPrompt(1) },
	{ key = "P", mods = "CTRL|SHIFT", action = act.ActivateCommandPalette },

	-- Clipboard & Font size
	{ key = "C", mods = "CTRL|SHIFT", action = act.CopyTo("Clipboard") },
	{ key = "V", mods = "CTRL|SHIFT", action = act.PasteFrom("Clipboard") },
	{ key = "=", mods = "CTRL", action = act.IncreaseFontSize },
	{ key = "-", mods = "CTRL", action = act.DecreaseFontSize },
	{ key = "0", mods = "CTRL", action = act.ResetFontSize },

	-- Tabs & Splits
	{ key = "T", mods = "CTRL|SHIFT", action = act.SpawnTab("CurrentPaneDomain") },
	{ key = "W", mods = "CTRL|SHIFT", action = act.CloseCurrentTab({ confirm = false }) },
	{ key = "Tab", mods = "CTRL", action = act.ActivateTabRelative(1) },
	{ key = "Tab", mods = "CTRL|SHIFT", action = act.ActivateTabRelative(-1) },
	{ key = "|", mods = "CTRL|SHIFT", action = act.SplitHorizontal({ domain = "CurrentPaneDomain" }) },
	{ key = "S", mods = "CTRL|SHIFT", action = act.SplitVertical({ domain = "CurrentPaneDomain" }) },
	{ key = "H", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Left") },
	{ key = "J", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Down") },
	{ key = "K", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Up") },
	{ key = "L", mods = "CTRL|SHIFT", action = act.ActivatePaneDirection("Right") },
	{ key = "Z", mods = "CTRL|SHIFT", action = act.TogglePaneZoomState },
}

return config
