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

local function read_text(address)
  local s = {}
  for i = 0, 31 do
    local c = wml.read_u16(address + i * 2)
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
  local t = by_name[read_text(target + NAME)]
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

local function mark_everyone(ctx, except)
  local player, checked = wml.read_u32(PLAYER), 0
  if player == 0 then return end
  for index = 0, 4095 do
    local human = wml.read_u32(OBJECTS + 12 + index * 16)
    if human ~= 0 and human ~= player and human ~= except
       and wml.read_u32(human + KIND) == HUMAN
       and (wml.read_u32(human + HANDLE) & 0xFFFF) == index
       and wml.read_u32(human + MODEL) ~= 0 and wml.read_u32(human + VARIANT) ~= 0
       and wml.read_f32(human + HIT_POINTS) > 0 then
      ctx:set_r(3, human)
      ctx:call(CHECK_HUMAN)
      checked = checked + 1
    end
  end
  return checked
end

if wml.setting("mark_nearby", true) then
  local ok, why = pcall(wml.hook, PIN_TARGET, function(ctx)
    ctx:call_original()
    local result = ctx:r(3)
    local checked = mark_everyone(ctx)
    if checked then wml.log("pinned: checked " .. checked .. " people already here") end
    ctx:set_r(3, result)
  end)
  if not ok then wml.log("people already here won't be marked: " .. tostring(why)) end
end

-- A target who dies without counting stays on the list, but the game leaves the
-- crosshair on the body. Take it off, and say so if the weapon was the reason.
local HUMAN_DIED     = 0x821CA150  -- (human, killer, flag, weapon, flag): counts the kill
local FIND_TARGET    = 0x821CA550  -- (hit list, human) -> target number, or -1
local REMOVE_MARKERS = 0x822EC450  -- (kind, group)
local MESSAGE        = 0x82367568  -- (UTF-16 text*, f1 = seconds)
local CROSSHAIR, CROSSHAIR_GROUP = 43, 4
-- Hit list: *+0 its targets, +4 bit 0x80 started, +5 one byte per target, 0 = done
local LISTS, LIST_COUNT, LIST_SIZE = 0x838F8F28, 0x82B28FE0, 152
local TARGETS, TARGET_SIZE = 56, 100
local TARGET_WEAPON = 84
local WEAPON_BASE, WEAPON_ITEM, ITEM_NAME = 8, 32, 4
local PIN_SHOWN = 0x8300F80F       -- byte
local PIN       = 0x8302773C       -- 1 = a target, +4 hit list, +8 target number
local MISSION, NO_HITMAN = 0x82B3106C, 0x8370DB31  -- kills don't count during most missions
local say_why = wml.setting("wrong_weapon_message", true)

local function find_target(ctx, human)
  for i = 0, math.min(wml.read_u32(LIST_COUNT), 16) - 1 do
    local list = LISTS + i * LIST_SIZE
    if wml.read_u8(list + 4) & 0x80 ~= 0 then
      ctx:set_r(3, list)
      ctx:set_r(4, human)
      ctx:call(FIND_TARGET)
      local number = ctx:r(3) & 0xFFFFFFFF
      if number ~= 0xFFFFFFFF then return list, number end
    end
  end
end

local function is_pinned(list, number)
  return wml.read_u8(PIN_SHOWN) ~= 0 and wml.read_u32(PIN) == 1
     and wml.read_u32(PIN + 4) == list and wml.read_u32(PIN + 8) == number
end

-- The weapon the target needs, if the one used is neither it nor a version of it.
local function missed_weapon(target, used)
  local needed = wml.read_u32(target + TARGET_WEAPON)
  if needed == 0 or used == needed then return nil end
  if used ~= 0 and wml.read_u32(used + WEAPON_BASE) == needed then return nil end
  return needed
end

local function show(ctx, text)
  local r1, f1 = ctx:r(1), ctx:f(1)
  local buffer = (r1 & 0xFFFFFFFF) - 0x800
  for i = 1, #text do wml.write_u16(buffer + (i - 1) * 2, text:byte(i)) end
  wml.write_u16(buffer + #text * 2, 0)
  ctx:set_r(3, buffer)
  ctx:set_f(1, 6.0)
  ctx:set_r(1, r1 - 0x6000)
  ctx:call(MESSAGE)
  ctx:set_r(1, r1)
  ctx:set_f(1, f1)
end

local function not_counted(ctx, human, list, number, killer, used)
  if is_pinned(list, number) then
    ctx:set_r(3, CROSSHAIR)
    ctx:set_r(4, CROSSHAIR_GROUP)
    ctx:call(REMOVE_MARKERS)
    mark_everyone(ctx, human)  -- others who are this target keep theirs
  end
  local target = wml.read_u32(list) + TARGETS + number * TARGET_SIZE
  local name = read_text(target + NAME)
  local by_player = killer ~= 0 and killer == wml.read_u32(PLAYER)
  local in_mission = wml.read_u32(MISSION) ~= 0 and wml.read_u8(NO_HITMAN) ~= 0
  local needed = by_player and not in_mission and missed_weapon(target, used)
  local item = needed and wml.read_u32(needed + WEAPON_ITEM) or 0
  local weapon = item ~= 0 and wml.read_u32(item + ITEM_NAME) or 0
  if weapon == 0 then
    wml.log(name .. " died, not counted")
    return
  end
  local text = "Wrong weapon: " .. name .. " needs the " .. read_text(weapon) .. "."
  wml.log(text)
  if say_why then show(ctx, text) end
end

local ok, why = pcall(wml.hook, HUMAN_DIED, function(ctx)
  local human, killer, used = ctx:r(3) & 0xFFFFFFFF, ctx:r(4) & 0xFFFFFFFF, ctx:r(6) & 0xFFFFFFFF
  local saved = {}
  for i = 3, 7 do saved[i] = ctx:r(i) end
  local list, number
  if human ~= 0 and wml.read_u32(human + MODEL) ~= 0 and wml.read_u32(human + VARIANT) ~= 0 then
    list, number = find_target(ctx, human)
  end
  for i = 3, 7 do ctx:set_r(i, saved[i]) end
  ctx:call_original()
  if list and wml.read_u8(list + 5 + number) ~= 0 then
    not_counted(ctx, human, list, number, killer, used)
  end
end)
if not ok then wml.log("crosshairs stay on bodies: " .. tostring(why)) end
