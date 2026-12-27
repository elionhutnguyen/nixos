local wezterm = require("wezterm")
local act = wezterm.action
local config = wezterm.config_builder()

local function appearance_settings(appearance)
	if appearance and appearance:find("Dark") then
		return "Catppuccin Mocha", 1.0
	end
	return "Catppuccin Latte", 1.0
end

-- Make Catppuccin Latte's ANSI color 8 (zsh-autosuggestions) readable
local latte = wezterm.color.get_builtin_schemes()["Catppuccin Latte"]
if latte and latte.brights then
	latte.brights[1] = "#6c6f85"
	config.color_schemes = {
		["Catppuccin Latte"] = latte,
	}
end

wezterm.on("window-config-reloaded", function(window, _pane)
	local overrides = window:get_config_overrides() or {}
	local scheme, opacity = appearance_settings(window:get_appearance())
	if overrides.color_scheme ~= scheme or overrides.window_background_opacity ~= opacity then
		overrides.color_scheme = scheme
		overrides.window_background_opacity = opacity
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
		wezterm.executable_dir .. "/wezterm",
		"start",
		"--always-new-process",
		"--class",
		"dev.elio.scrollback",
		"--",
		"sh",
		"-c",
		[[trap 'rm -f -- "$1"' EXIT; nvim "+normal! G" -- "$1"]],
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
config.notification_handling = "SuppressFromFocusedTab"
config.scrollback_lines = 20000
config.enable_kitty_graphics = true

-- Appearance & automatic Light/Dark Catppuccin theme
local initial_scheme, initial_opacity = appearance_settings(wezterm.gui and wezterm.gui.get_appearance() or "Dark")
config.font = wezterm.font("JetBrainsMono Nerd Font")
config.font_size = 12.0
config.window_background_opacity = initial_opacity
config.window_padding = { left = 10, right = 10, top = 8, bottom = 8 }
config.color_scheme = initial_scheme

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
	-- Custom additions (built-in defaults remain active; Umbriel handles tiling)
	{ key = "[", mods = "ALT", action = act.ActivateCopyMode },
	{ key = "E", mods = "CTRL|SHIFT", action = act.EmitEvent("edit-scrollback-in-nvim") },
	{ key = "UpArrow", mods = "CTRL|SHIFT", action = act.ScrollToPrompt(-1) },
	{ key = "DownArrow", mods = "CTRL|SHIFT", action = act.ScrollToPrompt(1) },
}

return config
