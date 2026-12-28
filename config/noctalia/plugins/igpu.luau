local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function refresh()
	noctalia.runAsync({ "gpu-ctl", "status", "igpu" }, function(res)
		local out = trim(res and res.stdout or "")
		local val = out ~= "" and out or "n/a"
		local usage, temp = val:match("^(%S+)%s+(%S+)$")
		barWidget.setText(usage or val)
		local rows = {
			{ "Device", "AMD iGPU" },
			{ "Usage", usage or val },
		}
		if temp then
			table.insert(rows, { "Temp", temp })
		end
		table.insert(rows, { "Click", "Open nvtop" })
		barWidget.setTooltip(rows)
	end)
end

function update()
	noctalia.setUpdateInterval(5000)
	barWidget.setGlyph("brand-amd")
	refresh()
end

function onClick()
	noctalia.runAsync(
		{ "wezterm", "start", "--always-new-process", "--class", "dev.elio.sysmon", "--", "nvtop" },
		function() end
	)
end
