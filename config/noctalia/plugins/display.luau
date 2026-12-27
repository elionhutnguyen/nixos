local function trim(s)
	return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function parseOutputs(raw)
	local outputs = {}
	local current = nil
	for line in (raw .. "\n"):gmatch("([^\n]*)\n") do
		local name = line:match("^([^%s:]+)")
		if name then
			current = {
				name = name,
				enabled = false,
				configName = name,
				mode = "n/a",
				hz = nil,
				hdr = "off",
				scanout = "n/a",
			}
			table.insert(outputs, current)
		elseif current then
			local en = line:match("^%s+Enabled:%s+(%S+)")
			if en then
				current.enabled = (en:lower() == "yes" or en:lower() == "true")
			else
				local cfg = line:match('^%s+Config name:%s+"(.-)"')
				if cfg then
					current.configName = cfg
				else
					local hdr = line:match("^%s+HDR:%s+(.+)$")
					if hdr then
						current.hdr = trim(hdr)
					else
						local scanout = line:match("^%s+Direct scanout:%s+(.+)$")
						if scanout then
							current.scanout = trim(scanout)
						elseif line:find("current)", 1, true) then
							local res, hz = line:match("^%s+(%d+x%d+)%s+@%s+([%d%.]+)%s+Hz")
							if res and hz then
								current.mode = res .. " @ " .. hz .. " Hz"
								current.hz = tonumber(hz)
							end
						end
					end
				end
			end
		end
	end
	return outputs
end

local function refresh()
	noctalia.runAsync({ "umbriel", "outputs" }, function(res)
		local out = res and res.stdout or ""
		local outputs = parseOutputs(out)

		local ext = nil
		local internal = nil
		for _, o in ipairs(outputs) do
			if o.enabled then
				if o.name:sub(1, 3) == "eDP" then
					if not internal then
						internal = o
					end
				else
					if not ext then
						ext = o
					end
				end
			end
		end

		local layoutLabel = "Unknown"
		if ext and internal then
			layoutLabel = "Extend"
		elseif ext then
			layoutLabel = "External Only"
		elseif internal then
			layoutLabel = "Laptop Only"
		end

		local target = ext or internal
		if ext then
			local roundedHz = ext.hz and string.format("%.0f", ext.hz) or "?"
			local h = ext.hdr:lower()
			local isHdr = (h == "on" or h:sub(1, 3) == "on " or h:find("active", 1, true) ~= nil)
				and h:find("inactive", 1, true) == nil
				and h ~= "off"
			local tag = isHdr and "HDR" or "SDR"
			barWidget.setGlyph("device-desktop")
			barWidget.setText(roundedHz .. " " .. tag)
		elseif internal then
			barWidget.setGlyph("device-laptop")
			barWidget.setText("eDP")
		else
			barWidget.setGlyph("device-laptop")
			barWidget.setText("n/a")
		end

		barWidget.setTooltip({
			{ "Layout", layoutLabel },
			{ "Display", target and target.configName or "n/a" },
			{ "Mode", target and target.mode or "n/a" },
			{ "HDR", target and target.hdr or "n/a" },
			{ "Scanout", target and target.scanout or "n/a" },
			{ "Click", "Open display-mode" },
		})
	end)
end

local initialized = false

function update()
	noctalia.setUpdateInterval(5000)
	if not initialized then
		initialized = true
		barWidget.setGlyph("device-laptop")
	end
	refresh()
end

function onClick()
	noctalia.runAsync(
		{ "wezterm", "start", "--always-new-process", "--class", "dev.elio.display-mode", "--", "display-mode" },
		function() end
	)
end
