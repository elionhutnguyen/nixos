hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "1.0" })

hl.config({
	general = {
		layout = "scrolling",
		gaps_in = 2,
		gaps_out = 2,
		border_size = 2,
		col = {
			active_border = {
				colors = { "rgba(7287fdee)", "rgba(89b4faee)" },
				angle = 45,
			},
			inactive_border = "rgba(6c708655)",
		},
	},
	scrolling = {
		fullscreen_on_one_column = true,
		column_width = 0.5,
		explicit_column_widths = "0.333, 0.5, 0.667, 1.0",
		focus_fit_method = 1,
		follow_focus = 1,
		wrap_focus = true,
		wrap_swapcol = true,
	},
	dwindle = {
		preserve_split = true,
	},
	master = {
		new_status = "inherit",
	},
	decoration = {
		rounding = 10,
		rounding_power = 4.0,
		shadow = {
			enabled = true,
			range = 16,
			render_power = 3,
			color = "rgba(00000038)",
		},
		blur = {
			enabled = true,
			xray = false,
			size = 5,
			passes = 3,
			vibrancy = 0.1696,
			popups = true,
			popups_ignorealpha = 0.4,
		},
	},
	group = {
		col = {
			border_active = {
				colors = { "rgba(7287fdee)", "rgba(89b4faee)" },
				angle = 45,
			},
			border_inactive = "rgba(6c708655)",
		},
		groupbar = {
			enabled = true,
			font_family = "Inter",
			font_size = 11,
			height = 20,
			gradients = true,
			gradient_rounding = 6,
			gaps_in = 4,
			gaps_out = 4,
			col = {
				active = "rgba(7287fdcc)",
				inactive = "rgba(6c708644)",
			},
			text_color = "rgba(cdd6f4ff)",
		},
	},
	animations = {
		enabled = true,
	},
	input = {
		kb_layout = "us",
		kb_options = "caps:escape",
		repeat_delay = 300,
		repeat_rate = 40,
		numlock_by_default = true,
		accel_profile = "flat",
		sensitivity = 0.0,
		touchpad = {
			natural_scroll = true,
			tap_to_click = true,
			scroll_factor = 0.5,
		},
	},
	misc = {
		force_default_wallpaper = 0,
		disable_hyprland_logo = true,
	},
	cursor = {
		inactive_timeout = 3,
	},
	binds = {
		workspace_back_and_forth = 1,
		movefocus_cycles_groupfirst = true,
	},
})

hl.curve("easeOutQuint", { type = "bezier", points = { { 0.23, 1 }, { 0.32, 1 } } })
hl.curve("quick", { type = "bezier", points = { { 0.15, 0 }, { 0.1, 1 } } })

hl.animation({ leaf = "windows", enabled = true, speed = 4, bezier = "easeOutQuint", style = "popin 85%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 3, bezier = "quick", style = "popin 85%" })
hl.animation({ leaf = "fade", enabled = true, speed = 3, bezier = "quick" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 4, bezier = "easeOutQuint", style = "slide" })
hl.animation({ leaf = "windowsMove", enabled = true, speed = 4, bezier = "easeOutQuint", style = "slide" })
hl.animation({
	leaf = "specialWorkspace",
	enabled = true,
	speed = 4,
	bezier = "easeOutQuint",
	style = "slidefadevert -40%",
})

hl.window_rule({
	name = "noctalia-float",
	match = { class = "^dev\\.noctalia\\.Noctalia$" },
	float = true,
})

hl.window_rule({
	name = "ripdrag-float",
	match = { class = "^(it\\.catboy\\.ripdrag|ripdrag)$" },
	float = true,
})

hl.window_rule({
	name = "cheatsheet-float",
	match = { class = "^dev\\.elio\\.cheatsheet$" },
	float = true,
	center = true,
	size = { "monitor_w * 0.78", "monitor_h * 0.80" },
})

hl.window_rule({
	name = "display-mode-float",
	match = { class = "^dev\\.elio\\.display-mode$" },
	float = true,
	center = true,
	size = { "monitor_w * 0.48", "monitor_h * 0.36" },
})

hl.window_rule({
	name = "dialogs-and-ime-float",
	match = {
		class = "^(org\\.gnome\\.Polkit.*|polkit-gnome-authentication-agent-1|xdg-desktop-portal.*|org\\.fcitx\\..*|fcitx5-config-qt)$",
	},
	float = true,
})

hl.window_rule({
	name = "dialog-titles-float",
	match = { title = "^(Picture-in-Picture|Open File.*|Save File.*)$" },
	float = true,
})

hl.window_rule({
	name = "screencast-privacy",
	match = { class = "^(org\\.gnome\\.Polkit.*|polkit-gnome-authentication-agent-1|xdg-desktop-portal.*)$" },
	no_screen_share = true,
})

hl.layer_rule({
	name = "noctalia-blur",
	match = { namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$" },
	blur = true,
	blur_popups = true,
	ignore_alpha = 0.5,
	no_anim = true,
})

local LAYOUTS = { "scrolling", "dwindle", "master" }

local function active_workspace()
	return hl.get_active_special_workspace() or hl.get_active_workspace()
end

local function layout_bind(map)
	return function()
		local ws = active_workspace()
		if not ws then
			return
		end
		local action = map[ws.tiled_layout] or map.default
		if action then
			hl.dispatch(action)
		end
	end
end

hl.bind(
	"SUPER + slash",
	hl.dsp.exec_cmd("ghostty --class=dev.elio.cheatsheet -e keys"),
	{ description = "Keybindings CheatSheet" }
)
hl.bind("SUPER + T", hl.dsp.exec_cmd("ghostty"), { description = "Open a Terminal" })
hl.bind(
	"SUPER + SHIFT + T",
	hl.dsp.exec_cmd("noctalia msg theme-mode-toggle"),
	{ description = "Toggle Light/Dark Theme" }
)
hl.bind("SUPER + D", hl.dsp.exec_cmd("noctalia msg panel-toggle launcher"), { description = "Application Launcher" })
hl.bind("SUPER + S", hl.dsp.exec_cmd("noctalia msg panel-toggle control-center"), { description = "Control Center" })
hl.bind("SUPER + B", hl.dsp.exec_cmd("noctalia msg bar-toggle"), { description = "Toggle Top Bar" })
hl.bind(
	"SUPER + CTRL + V",
	hl.dsp.exec_cmd("noctalia msg panel-toggle clipboard"),
	{ description = "Clipboard History" }
)
hl.bind("SUPER + E", hl.dsp.exec_cmd("ghostty -e yazi"), { description = "File Manager" })
hl.bind("SUPER + ALT + L", hl.dsp.exec_cmd("noctalia msg session lock"), { description = "Lock the Screen" })
hl.bind("SUPER + X", hl.dsp.exec_cmd("noctalia msg panel-toggle session"), { description = "Session Power Menu" })
hl.bind("SUPER + ALT + 1", hl.dsp.exec_cmd("checkai fast"), { description = "CheckAI Fast (OpenRouter)" })
hl.bind("SUPER + ALT + 2", hl.dsp.exec_cmd("checkai deep"), { description = "CheckAI Deep (agy Sonnet)" })
hl.bind("SUPER + ALT + 3", hl.dsp.exec_cmd("checkai send pplx"), { description = "CheckAI Send (Perplexity)" })
hl.bind("SUPER + ALT + 4", hl.dsp.exec_cmd("checkai back"), { description = "CheckAI Reconcile (Back)" })
hl.bind(
	"SUPER + P",
	hl.dsp.exec_cmd("ghostty --class=dev.elio.display-mode -e display-mode"),
	{ description = "Display Mode (Extend/Mirror/Only)" }
)
hl.bind(
	"SUPER + SHIFT + S",
	hl.dsp.exec_cmd(
		[[sh -c 'grim -o "$(hyprctl -j monitors | jq -r ".[] | select(.focused) | .name")" -t ppm - | satty -f - --fullscreen --early-exit --copy-command wl-copy']]
	),
	{ description = "Screenshot & Annotate (Satty)" }
)

hl.bind("SUPER + ALT + space", function()
	local ws = active_workspace()
	if not ws then
		return
	end
	local current = ws.tiled_layout
	local idx = 1
	for i, name in ipairs(LAYOUTS) do
		if name == current then
			idx = i
			break
		end
	end
	local next_layout = LAYOUTS[(idx % #LAYOUTS) + 1]
	hl.workspace_rule({ workspace = tostring(ws.id), layout = next_layout })
	hl.notification.create({
		text = "Workspace " .. tostring(ws.id) .. " layout: " .. next_layout,
		timeout = 2000,
		icon = "info",
	})
end, { description = "Cycle workspace layout (scrolling/dwindle/master)" })

hl.bind("SUPER + Q", hl.dsp.window.close(), { description = "Close window" })
hl.bind("SUPER + V", hl.dsp.window.float({ action = "toggle" }), { description = "Toggle window floating" })
hl.bind(
	"SUPER + F",
	hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }),
	{ description = "Maximize window" }
)
hl.bind(
	"SUPER + SHIFT + F",
	hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }),
	{ description = "Fullscreen window" }
)

hl.bind("SUPER + Tab", hl.dsp.focus({ monitor = "+1" }), { description = "Focus next monitor" })
hl.bind(
	"SUPER + SHIFT + Tab",
	hl.dsp.window.move({ monitor = "+1", follow = true }),
	{ description = "Move window to next monitor" }
)
hl.bind(
	"SUPER + CTRL + Tab",
	hl.dsp.workspace.move({ monitor = "+1" }),
	{ description = "Move workspace to next monitor" }
)
hl.bind("SUPER + grave", hl.dsp.focus({ workspace = "previous" }), { description = "Previous workspace" })
hl.bind("SUPER + SHIFT + grave", hl.dsp.workspace.toggle_special("scratch"), { description = "Toggle scratchpad" })
hl.bind(
	"SUPER + CTRL + grave",
	hl.dsp.window.move({ workspace = "special:scratch", follow = false }),
	{ description = "Send window to scratchpad" }
)
hl.bind("SUPER + U", hl.dsp.focus({ workspace = "r+1" }), { description = "Focus next workspace" })
hl.bind("SUPER + I", hl.dsp.focus({ workspace = "r-1" }), { description = "Focus previous workspace" })
hl.bind(
	"SUPER + CTRL + U",
	hl.dsp.window.move({ workspace = "r+1" }),
	{ description = "Move window to next workspace" }
)
hl.bind(
	"SUPER + CTRL + I",
	hl.dsp.window.move({ workspace = "r-1" }),
	{ description = "Move window to previous workspace" }
)

hl.bind(
	"SUPER + H",
	layout_bind({
		scrolling = hl.dsp.layout("focus l"),
		default = hl.dsp.focus({ direction = "left" }),
	}),
	{ description = "Focus left" }
)
hl.bind("SUPER + J", hl.dsp.focus({ direction = "down" }), { description = "Focus down" })
hl.bind("SUPER + K", hl.dsp.focus({ direction = "up" }), { description = "Focus up" })
hl.bind(
	"SUPER + L",
	layout_bind({
		scrolling = hl.dsp.layout("focus r"),
		default = hl.dsp.focus({ direction = "right" }),
	}),
	{ description = "Focus right" }
)

hl.bind(
	"SUPER + CTRL + H",
	layout_bind({
		scrolling = hl.dsp.layout("swapcol l"),
		default = hl.dsp.window.swap({ direction = "left" }),
	}),
	{ description = "Move/swap window left" }
)
hl.bind(
	"SUPER + CTRL + L",
	layout_bind({
		scrolling = hl.dsp.layout("swapcol r"),
		default = hl.dsp.window.swap({ direction = "right" }),
	}),
	{ description = "Move/swap window right" }
)
hl.bind("SUPER + CTRL + J", hl.dsp.window.swap({ direction = "down" }), { description = "Swap window down" })
hl.bind("SUPER + CTRL + K", hl.dsp.window.swap({ direction = "up" }), { description = "Swap window up" })

hl.bind(
	"SUPER + R",
	layout_bind({
		scrolling = hl.dsp.layout("colresize +conf"),
		dwindle = hl.dsp.layout("togglesplit"),
		master = hl.dsp.layout("swapwithmaster"),
	}),
	{ description = "Cycle column width / layout action" }
)
hl.bind(
	"SUPER + SHIFT + R",
	layout_bind({
		scrolling = hl.dsp.layout("colresize -conf"),
		dwindle = hl.dsp.layout("swapsplit"),
		master = hl.dsp.layout("orientationcycle"),
	}),
	{ description = "Reverse column width / layout action" }
)
hl.bind(
	"SUPER + bracketleft",
	layout_bind({
		scrolling = hl.dsp.layout("consume_or_expel prev"),
	}),
	{ description = "Consume or expel window left" }
)
hl.bind(
	"SUPER + bracketright",
	layout_bind({
		scrolling = hl.dsp.layout("consume_or_expel next"),
	}),
	{ description = "Consume or expel window right" }
)
hl.bind(
	"SUPER + comma",
	layout_bind({
		scrolling = hl.dsp.layout("consume"),
	}),
	{ description = "Consume window into column" }
)
hl.bind(
	"SUPER + period",
	layout_bind({
		scrolling = hl.dsp.layout("expel"),
	}),
	{ description = "Expel window from column" }
)
hl.bind(
	"SUPER + C",
	layout_bind({
		scrolling = hl.dsp.layout("center"),
		default = hl.dsp.window.center(),
	}),
	{ description = "Center column / floating window" }
)
hl.bind(
	"SUPER + CTRL + F",
	layout_bind({
		scrolling = hl.dsp.layout("fit expand"),
	}),
	{ description = "Expand column to available width" }
)
hl.bind("SUPER + W", hl.dsp.group.toggle(), { description = "Toggle tabbed window group" })
hl.bind(
	"SUPER + minus",
	layout_bind({
		scrolling = hl.dsp.layout("colresize -0.1"),
		default = hl.dsp.window.resize({ x = -50, y = 0, relative = true }),
	}),
	{ repeating = true, description = "Shrink column or window width" }
)
hl.bind(
	"SUPER + equal",
	layout_bind({
		scrolling = hl.dsp.layout("colresize +0.1"),
		default = hl.dsp.window.resize({ x = 50, y = 0, relative = true }),
	}),
	{ repeating = true, description = "Grow column or window width" }
)
hl.bind(
	"SUPER + SHIFT + minus",
	hl.dsp.window.resize({ x = 0, y = -50, relative = true }),
	{ repeating = true, description = "Shrink window height" }
)
hl.bind(
	"SUPER + SHIFT + equal",
	hl.dsp.window.resize({ x = 0, y = 50, relative = true }),
	{ repeating = true, description = "Grow window height" }
)

for i = 1, 9 do
	hl.bind("SUPER + " .. i, hl.dsp.focus({ workspace = i }), { description = "Focus workspace " .. i })
	hl.bind(
		"SUPER + CTRL + " .. i,
		hl.dsp.window.move({ workspace = i }),
		{ description = "Move window to workspace " .. i }
	)
end

hl.bind(
	"XF86AudioRaiseVolume",
	hl.dsp.exec_cmd("noctalia msg volume-up"),
	{ locked = true, repeating = true, description = "Volume up" }
)
hl.bind(
	"XF86AudioLowerVolume",
	hl.dsp.exec_cmd("noctalia msg volume-down"),
	{ locked = true, repeating = true, description = "Volume down" }
)
hl.bind(
	"XF86MonBrightnessUp",
	hl.dsp.exec_cmd("noctalia msg brightness-up"),
	{ locked = true, repeating = true, description = "Brightness up" }
)
hl.bind(
	"XF86MonBrightnessDown",
	hl.dsp.exec_cmd("noctalia msg brightness-down"),
	{ locked = true, repeating = true, description = "Brightness down" }
)

hl.bind("XF86AudioMute", hl.dsp.exec_cmd("noctalia msg volume-mute"), { locked = true, description = "Mute audio" })
hl.bind(
	"XF86AudioMicMute",
	hl.dsp.exec_cmd("noctalia msg mic-mute"),
	{ locked = true, description = "Mute microphone" }
)
hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Play / Pause media" })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true, description = "Pause media" })
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("playerctl stop"), { locked = true, description = "Stop media" })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true, description = "Previous track" })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true, description = "Next track" })

hl.bind(
	"switch:on:Lid Switch",
	hl.dsp.exec_cmd("noctalia msg session lock"),
	{ locked = true, description = "Lock on lid close" }
)

hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true, description = "Drag window" })
hl.bind("SUPER + mouse:273", hl.dsp.window.resize(), { mouse = true, description = "Resize window" })

hl.bind("SUPER + SHIFT + E", hl.dsp.exec_cmd("uwsm stop"), { description = "Exit Hyprland (UWSM)" })
