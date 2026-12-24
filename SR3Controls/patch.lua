-- Tutorial and help texts that name a button this layout moves. The game's
-- texts name an action (<btn sprint>) and show its Scheme A button; they get
-- the button of the layout in mod.ini instead.
local LAYOUT = dofile(wml.mod_folder .. "/layout.lua")
local layouts = LAYOUT.load()

local TAG = { A = "a", B = "B", X = "x", Y = "y", LB = "lbump", RB = "rbump", LT = "ltrig", RT = "rtrig" }
local ORDER = { "A", "B", "X", "Y", "LB", "RB", "LT", "RT" }

-- The texts, and the Scheme A button behind each tag in them.
local FOOT = { ["sprint"] = "RB", ["jump"] = "X", ["reload"] = "A", ["lbump"] = "LB",
               ["attack 1"] = "RT", ["attack 2"] = "LT", ["rtrig"] = "RT", ["ltrig"] = "LT" }
local DRIVE = { ["accelerate"] = "A", ["brake"] = "X", ["handbrake"] = "LT", ["firearm"] = "RT",
                ["look left"] = "LB", ["look right"] = "RB" }
local TEXTS = {
  TUT_SPRINT_MESSAGE = { "foot", FOOT },
  HELP_TEXT_ON_FOOT_COMBAT = { "foot", FOOT },
  HELP_TEXT_ON_FOOT_CONTROLS = { "foot", FOOT },
  HUD_USE_HAND_BRAKE_MESSAGE = { "drive", DRIVE },
  HELP_TEXT_DRIVING_COMBAT = { "drive", DRIVE },
  HELP_TEXT_DRIVING_CONTROLS = { "drive", DRIVE },
}

-- The button to press for exactly this Scheme A button (or "LB+RB"); the
-- button itself when several do it. nil: nothing does.
local function press_for(context, wanted)
  local want = LAYOUT.parse(wanted)
  local function same(name)
    local t = layouts[context][name]
    return t and t.buttons == want.buttons and t.lt == want.lt and t.rt == want.rt
  end
  if TAG[wanted] and same(wanted) then return wanted end
  for _, name in ipairs(ORDER) do if same(name) then return name end end
end

local function reword(text, context, tags)
  local both = press_for(context, "LB+RB")
  if both then
    text = text:gsub("<btn lbump> and <btn rbump>", "<btn " .. TAG[both] .. ">")
    text = text:gsub("let go of the bumpers", "let go of the button")
  end
  -- "Hold down <look left> to snap the camera ...": a paragraph about a
  -- button that is gone goes too.
  local parts, at = {}, 1
  while true do
    local s, e = text:find("\\n\\n", at, true)
    local part = text:sub(at, s and s - 1 or -1)
    local gone = false
    part = part:gsub("<btn ([^>]+)>", function(tag)
      if not tags[tag] then return nil end
      local name = press_for(context, tags[tag])
      if name then return "<btn " .. TAG[name] .. ">" end
      if tag:find("^look ") then gone = true end
    end)
    if not gone then parts[#parts + 1] = part end
    if not s then break end
    at = e + 1
  end
  return table.concat(parts, "\\n\\n")
end

local function utf16(s) return (s:gsub(".", "%0\0")) end
local NEWLINE = utf16("\r\n")

for _, pack in ipairs({ "misc.vpp_xbox2", "misc2.vpp_xbox2" }) do
  local text = wml.packfile_read(pack, "US_Strings.txt")
  local changed = 0
  for key, how in pairs(text and TEXTS or {}) do
    local _, before = text:find(NEWLINE .. utf16(key .. "="), 1, true)
    local after = before and text:find(NEWLINE, before + 1, true)
    local line = after and text:sub(before + 1, after - 1)
    -- plain characters only (every second byte 0), so it can be handled as ASCII
    if line and #line % 2 == 0 and not line:gsub("(.)%z", ""):find(".") then
      local old = line:gsub("(.)%z", "%1")
      local new = reword(old, how[1], how[2])
      if new ~= old then
        text = text:sub(1, before) .. utf16(new) .. text:sub(after)
        changed = changed + 1
      end
    else
      wml.log(pack .. ": " .. key .. " left as it is")
    end
  end
  if changed > 0 then
    wml.packfile_write(pack, "US_Strings.txt", text)
    wml.log(pack .. ": " .. changed .. " help texts show the layout's buttons")
  end
end
