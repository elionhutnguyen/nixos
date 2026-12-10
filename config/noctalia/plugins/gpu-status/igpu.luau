local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function refresh()
  noctalia.runAsync({ "gpu-status", "igpu" }, function(res)
    local out = trim(res and res.stdout or "")
    local val = out ~= "" and out or "n/a"
    barWidget.setText(val)
    barWidget.setTooltip({
      { "Device", "AMD iGPU" },
      { "Busy", val },
      { "Click", "Open nvtop" },
    })
  end)
end

function update()
  noctalia.setUpdateInterval(3000)
  barWidget.setGlyph("cpu")
  refresh()
end

function onClick()
  noctalia.runAsync({ "ghostty", "-e", "nvtop" }, function() end)
end
