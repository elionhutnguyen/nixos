local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function refresh()
	noctalia.runAsync({ "gpu-ctl", "status", "dgpu" }, function(res)
		local out = trim(res and res.stdout or "")
		local val = out ~= "" and out or "n/a"
		local usage, temp = val:match("^(%S+)%s+(%S+)$")
		barWidget.setText(val)
		local rows = {
			{ "Device", "NVIDIA dGPU" },
			{ "Usage", (usage or val) == "0%" and not temp and "0% (Suspended)" or (usage or val) },
		}
		if temp then
			table.insert(rows, { "Temp", temp })
		end
		table.insert(rows, { "Click", "Open nvtop" })
		barWidget.setTooltip(rows)
	end)
end

function update()
	noctalia.setUpdateInterval(30000)
	barWidget.setGlyph("bolt")
	refresh()
end

function onClick()
	noctalia.runAsync(
		{ "wezterm", "start", "--always-new-process", "--class", "dev.elio.sysmon", "--", "nvtop" },
		function() end
	)
end
