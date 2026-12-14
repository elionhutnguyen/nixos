function update()
  noctalia.setUpdateInterval(2000)
  barWidget.setGlyph("database")
  local stats = noctalia.systemStats()
  if not stats or not stats.ram then
    barWidget.setText("n/a")
    barWidget.setTooltip("RAM stats unavailable")
    return
  end

  local r = stats.ram
  barWidget.setText(string.format("%.0f%%", r.usagePercent or 0))

  local rows = {
    { "RAM Usage", string.format("%.1f%%", r.usagePercent or 0) },
    { "Used", string.format("%.1f / %.1f GiB", (r.usedMb or 0) / 1024, (r.totalMb or 0) / 1024) },
  }
  if stats.swap and (stats.swap.totalMb or 0) > 0 then
    table.insert(rows, {
      "Swap",
      string.format("%.1f / %.1f GiB", (stats.swap.usedMb or 0) / 1024, stats.swap.totalMb / 1024),
    })
  end
  table.insert(rows, { "Click", "Open btop" })
  barWidget.setTooltip(rows)
end

function onClick()
  noctalia.runAsync({ "ghostty", "-e", "btop" }, function() end)
end
