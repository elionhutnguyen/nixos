local function trim(s)
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function refresh()
  noctalia.runAsync({ "gpu-status", "dgpu" }, function(res)
    local out = trim(res and res.stdout or "")
    barWidget.setText(out ~= "" and out or "n/a")
  end)
end

function update()
  noctalia.setUpdateInterval(5000)
  barWidget.setGlyph("bolt")
  refresh()
end

function onClick()
  noctalia.runAsync({ "ghostty", "-e", "nvtop" }, function() end)
end
