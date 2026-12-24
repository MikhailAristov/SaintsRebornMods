-- Hitman Retargeted, script part. The hit list can only name a district, so
-- wordings like "Arena (night)" are put in after the game has read a target.
local HINTS = dofile(wml.mod_folder .. "/hints.lua")

local READ_TARGET = 0x821C8230  -- (target*, table entry): fills in one target
-- Target: +0 name (UTF-16), +76 the text after "Can be found in:"
local NAME, FOUND_IN = 0, 76
local FIND_TEXT = 0x8251F318    -- (texts, hash of the key) -> text, or 0
local TEXTS     = 0x83E87D30
local CRC_TABLE = 0x832B5060

local function hash(key)
  local h = 0
  for i = 1, #key do
    h = (h >> 8) ~ wml.read_u32(CRC_TABLE + ((key:byte(i) ~ h) & 0xFF) * 4)
  end
  return h
end

local by_name = {}
for _, t in ipairs(HINTS.load()) do if t.text then by_name[t.name] = t end end

local function name_of(target)
  local s = {}
  for i = 0, 31 do
    local c = wml.read_u16(target + NAME + i * 2)
    if c == 0 then break end
    s[#s + 1] = c < 128 and string.char(c) or "?"
  end
  return table.concat(s)
end

local function text_for(ctx, key)
  ctx:set_r(3, TEXTS)
  ctx:set_r(4, hash(key))
  ctx:call(FIND_TEXT)
  return ctx:r(3) & 0xFFFFFFFF
end

wml.hook(READ_TARGET, function(ctx)
  local target = ctx:r(3) & 0xFFFFFFFF
  ctx:call_original()
  local result = ctx:r(3)
  local t = by_name[name_of(target)]
  -- Two targets are called Bill; the one with a wording has no district.
  if t and (t.district or wml.read_u32(target + FOUND_IN) == text_for(ctx, "HITMAN_DISPLAY_DISTRICT_UNKNOWN")) then
    local text = text_for(ctx, HINTS.key(t))
    if text ~= 0 then
      wml.write_u32(target + FOUND_IN, text)
      wml.log(t.name .. ": " .. t.text)
    else
      wml.log(t.name .. ": no text, the game's hint stays")
    end
  end
  ctx:set_r(3, result)
end)

-- The game puts the crosshair on a pinned target only when they spawn. After
-- pinning, run the game's own check on everyone who is already around too.
-- Pinning removes the previous crosshairs first, so nobody gets two.
local PIN_TARGET  = 0x822F01A0  -- (hit list, target number)
local CHECK_HUMAN = 0x821CA858  -- (human): crosshair if this is the pinned target
local PLAYER      = 0x8309ABEC  -- *: the player
local OBJECTS     = 0x830866C8  -- +12: object, 16 bytes apart, by handle & 0xFFFF
local HANDLE, KIND, MODEL, VARIANT, HIT_POINTS = 68, 72, 228, 568, 1912
local HUMAN = 1

local function mark_everyone(ctx)
  local player, checked = wml.read_u32(PLAYER), 0
  if player == 0 then return end
  for index = 0, 4095 do
    local human = wml.read_u32(OBJECTS + 12 + index * 16)
    if human ~= 0 and human ~= player and wml.read_u32(human + KIND) == HUMAN
       and (wml.read_u32(human + HANDLE) & 0xFFFF) == index
       and wml.read_u32(human + MODEL) ~= 0 and wml.read_u32(human + VARIANT) ~= 0
       and wml.read_f32(human + HIT_POINTS) > 0 then
      ctx:set_r(3, human)
      ctx:call(CHECK_HUMAN)
      checked = checked + 1
    end
  end
  wml.log("pinned: checked " .. checked .. " people already here")
end

if wml.setting("mark_nearby", true) then
  local ok, why = pcall(wml.hook, PIN_TARGET, function(ctx)
    ctx:call_original()
    local result = ctx:r(3)
    mark_everyone(ctx)
    ctx:set_r(3, result)
  end)
  if not ok then wml.log("people already here won't be marked: " .. tostring(why)) end
end
