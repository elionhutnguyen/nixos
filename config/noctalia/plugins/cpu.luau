function update()
	noctalia.setUpdateInterval(2000)
	barWidget.setGlyph("cpu")
	local stats = noctalia.systemStats()
	if not stats or not stats.cpu then
		barWidget.setText("n/a")
		barWidget.setTooltip("CPU stats unavailable")
		return
	end

	local c = stats.cpu
	local text = string.format("%.0f%%", c.usagePercent or 0)
	if c.tempC ~= nil then
		text = string.format("%s %.0f°C", text, c.tempC)
	end
	barWidget.setText(text)

	local rows = {
		{ "CPU Usage", string.format("%.1f%%", c.usagePercent or 0) },
	}
	if c.tempC ~= nil then
		table.insert(rows, { "Temp", string.format("%.0f°C", c.tempC) })
	end
	if c.freqMhz ~= nil then
		table.insert(rows, { "Freq", string.format("%.2f GHz", c.freqMhz / 1000) })
	end
	if stats.loadAvg and #stats.loadAvg >= 3 then
		table.insert(rows, {
			"Load",
			string.format("%.2f  %.2f  %.2f", stats.loadAvg[1], stats.loadAvg[2], stats.loadAvg[3]),
		})
	end
	table.insert(rows, { "Click", "Open btop" })
	barWidget.setTooltip(rows)
end

function onClick()
	noctalia.runAsync({ "ghostty", "-e", "btop" }, function() end)
end
