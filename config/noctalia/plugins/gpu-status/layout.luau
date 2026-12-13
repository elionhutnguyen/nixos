local ORDER = { "scrolling", "dwindle", "master", "stacking" }
local LABELS = {
  scrolling = { short = "SCR", full = "Scrolling" },
  dwindle = { short = "DWN", full = "Dwindle" },
  master = { short = "MST", full = "Master" },
  stacking = { short = "STK", full = "Stacking" },
}

local currentLayout = "scrolling"
local subscribed = false

local function render(layout)
  currentLayout = layout or "scrolling"
  local info = LABELS[currentLayout] or { short = currentLayout, full = currentLayout }
  barWidget.setGlyph("layout-grid")
  barWidget.setText(info.short)
  barWidget.setTooltip({
    { "Layout", info.full },
    { "Click", "Cycle layout (Mod+Alt+Space)" },
  })
end

local function applyWorkspaces(data)
  local list = (type(data) == "table" and data.workspaces) or data
  if type(list) ~= "table" then
    return
  end
  for _, ws in ipairs(list) do
    if type(ws) == "table" and ws.focused and ws.layout then
      render(ws.layout)
      return
    end
  end
end

function update()
  if subscribed then
    return
  end
  subscribed = true
  render(currentLayout)
  noctalia.compositor.subscribe({ events = { "workspaces" } }, function(event, data)
    if event == "workspaces" then
      applyWorkspaces(data)
    end
  end)
end

function onClick()
  local nextIdx = 1
  for i, name in ipairs(ORDER) do
    if name == currentLayout then
      nextIdx = (i % #ORDER) + 1
      break
    end
  end
  noctalia.umbriel.action({
    action = "workspace-set-layout",
    layout = ORDER[nextIdx],
  })
end
