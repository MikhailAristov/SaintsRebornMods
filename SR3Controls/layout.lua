-- The two layouts from mod.ini, for main.lua (the buttons) and patch.lua (the
-- texts): layouts[scheme][context][button you press] = what it is in the
-- game's own Scheme A.
local M = {}

M.BUTTON = {
  UP = 0x0001, DOWN = 0x0002, LEFT = 0x0004, RIGHT = 0x0008, START = 0x0010, BACK = 0x0020,
  LS = 0x0040, RS = 0x0080, LB = 0x0100, RB = 0x0200, A = 0x1000, B = 0x2000, X = 0x4000, Y = 0x8000,
}

local DEFAULTS = {
  A = {
    foot  = { A = "X", X = "A", RS = "LT" },
    drive = { RT = "A", LT = "X", LB = "RT", RB = "RT", A = "LT", X = "LB+RB", LS = "RS", RS = "LS" },
  },
  B = {
    foot  = { A = "X", X = "A", LB = "RB", RB = "LB", RS = "LT" },
    drive = { RT = "A", LT = "X", LB = "RT", RB = "NONE", A = "LT", X = "LB+RB", LS = "RS", RS = "LS" },
  },
}

-- The help texts that differ between A and B are in the game twice; main.lua
-- puts in the one for the chosen scheme.
M.TEXTS = {
  TUT_SPRINT_MESSAGE = "foot", HELP_TEXT_ON_FOOT_COMBAT = "foot", HELP_TEXT_ON_FOOT_CONTROLS = "foot",
  HUD_USE_HAND_BRAKE_MESSAGE = "drive", HELP_TEXT_DRIVING_COMBAT = "drive", HELP_TEXT_DRIVING_CONTROLS = "drive",
}
function M.key_b(key) return "SR3CONTROLS_B_" .. key end

-- "LB+RB" -> { buttons = bits, lt = bool, rt = bool }, or nil if a name is wrong.
local function parse(text)
  local out = { buttons = 0, lt = false, rt = false }
  for name in text:upper():gmatch("[^+%s]+") do
    if name == "LT" then out.lt = true
    elseif name == "RT" then out.rt = true
    elseif M.BUTTON[name] then out.buttons = out.buttons | M.BUTTON[name]
    elseif name ~= "NONE" then return nil end
  end
  return out
end
M.parse = parse

M.NAMES = { "LT", "RT" }
for name in pairs(M.BUTTON) do M.NAMES[#M.NAMES + 1] = name end

function M.load()
  local layouts = {}
  for scheme, contexts in pairs(DEFAULTS) do
    layouts[scheme] = {}
    for context, defaults in pairs(contexts) do
      local layout = {}
      for _, name in ipairs(M.NAMES) do
        local default = defaults[name] or name
        local key = (scheme .. "_" .. context .. "_" .. name):lower()
        local text = wml.setting(key, default)
        layout[name] = parse(text)
        if not layout[name] then
          wml.log(key .. " = " .. text .. ": unknown button, using " .. default)
          layout[name] = parse(default)
        end
      end
      layouts[scheme][context] = layout
    end
  end
  return layouts
end

-- The button to press for exactly this Scheme A button (or "LB+RB"); the
-- button itself when several do it. nil: nothing does.
local ORDER = { "A", "B", "X", "Y", "LB", "RB", "LT", "RT" }
function M.press_for(layout, wanted)
  local want = parse(wanted)
  local function same(name)
    local t = layout[name]
    return t and t.buttons == want.buttons and t.lt == want.lt and t.rt == want.rt
  end
  for _, name in ipairs(ORDER) do if name == wanted and same(name) then return name end end
  for _, name in ipairs(ORDER) do if same(name) then return name end end
end

return M
