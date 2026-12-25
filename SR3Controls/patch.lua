-- Tutorial and help texts that name a button this layout moves. The game's
-- texts name an action (<btn sprint>) and show its Scheme A button; they get
-- the button of the layouts in mod.ini instead: Scheme A's in the text itself,
-- and Scheme B's, where it differs, in a second text next to it.
local LAYOUT = dofile(wml.mod_folder .. "/layout.lua")
local layouts = LAYOUT.load()

local TAG = { A = "a", B = "B", X = "x", Y = "y", LB = "lbump", RB = "rbump", LT = "ltrig", RT = "rtrig" }

-- The texts, and the Scheme A button behind each tag in them.
local FOOT = { ["sprint"] = "RB", ["jump"] = "X", ["reload"] = "A", ["lbump"] = "LB",
               ["attack 1"] = "RT", ["attack 2"] = "LT", ["rtrig"] = "RT", ["ltrig"] = "LT" }
local DRIVE = { ["accelerate"] = "A", ["brake"] = "X", ["handbrake"] = "LT", ["firearm"] = "RT",
                ["look left"] = "LB", ["look right"] = "RB" }
local TAGS = { foot = FOOT, drive = DRIVE }

local function reword(text, layout, tags)
  local function press_for(wanted) return LAYOUT.press_for(layout, wanted) end
  local both = press_for("LB+RB")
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
      local name = press_for(tags[tag])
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

-- US_Strings.txt ends with the number of texts. New ones go before that line
-- and the number goes up by as many.
local function add_texts(text, lines, n)
  local tail = text:sub(-200):gsub("(.)%z", "%1")
  local spaces, count = tail:match("\r\n( *)(%d+)\r\n$")
  if not count then return nil end
  local width = #spaces + #count
  return text:sub(1, #text - 2 * (width + 4)) .. utf16(lines .. "\r\n" ..
    string.format("%" .. width .. "d", tonumber(count) + n) .. "\r\n")
end

for _, pack in ipairs({ "misc.vpp_xbox2", "misc2.vpp_xbox2" }) do
  local text = wml.packfile_read(pack, "US_Strings.txt")
  local changed, lines, extra = 0, "", 0
  for key, context in pairs(text and LAYOUT.TEXTS or {}) do
    local _, before = text:find(NEWLINE .. utf16(key .. "="), 1, true)
    local after = before and text:find(NEWLINE, before + 1, true)
    local line = after and text:sub(before + 1, after - 1)
    -- plain characters only (every second byte 0), so it can be handled as ASCII
    if line and #line % 2 == 0 and not line:gsub("(.)%z", ""):find(".") then
      local old = line:gsub("(.)%z", "%1")
      local a = reword(old, layouts.A[context], TAGS[context])
      local b = reword(old, layouts.B[context], TAGS[context])
      if a ~= b then
        -- Same length, so that each fits where the other was.
        local length = math.max(#a, #b)
        a, b = a .. (" "):rep(length - #a), b .. (" "):rep(length - #b)
        lines = lines .. "\r\n" .. LAYOUT.key_b(key) .. "=" .. b
        extra = extra + 1
      end
      if a ~= old then
        text = text:sub(1, before) .. utf16(a) .. text:sub(after)
        changed = changed + 1
      end
    else
      wml.log(pack .. ": " .. key .. " left as it is")
    end
  end
  if extra > 0 then
    local more = add_texts(text, lines, extra)
    if more then text = more else wml.log(pack .. ": no room for Scheme B's help texts") end
  end
  if changed + extra > 0 then
    wml.packfile_write(pack, "US_Strings.txt", text)
    wml.log(pack .. ": " .. changed .. " help texts show the layout's buttons, " .. extra .. " have a Scheme B version")
  end
end
