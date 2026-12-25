-- SR3 Controller Layout: changes the controller state the game reads, so its
-- own Scheme A answers to other buttons. The game's options choose between two
-- layouts, separately on foot and driving: Scheme A and Scheme B in mod.ini.
-- Scheme C is the game's own.

local INPUT_GET_STATE = 0x82788EC4  -- XamInputGetState(user, flags, state*)
-- state: +0 packet number, +4 u16 buttons, +6 / +7 left / right trigger
local PLAYER = 0x8309ABEC           -- *: the player

local LAYOUT = dofile(wml.mod_folder .. "/layout.lua")
local BUTTON = LAYOUT.BUTTON
local MAPPED = 0
for _, bit in pairs(BUTTON) do MAPPED = MAPPED | bit end

local threshold = math.max(1, math.min(255, math.floor(wml.setting("trigger_threshold", 50))))
local toggle_key = wml.setting("toggle_key", "F5")
local debug_log = wml.setting("debug", false)

local layouts = LAYOUT.load()

-- The schemes chosen in the options: 0 = A, 1 = B, 2 = C
local SCHEME = { foot = 0x829CC814, drive = 0x829CC810 }

local u8, u16, u32 = wml.read_u8, wml.read_u16, wml.read_u32

local function layout_for(context)
  local scheme = SCHEME[context] and u32(SCHEME[context])
  return scheme == 0 and layouts.A[context] or scheme == 1 and layouts.B[context] or nil
end

-- The layouts are written for the game's Scheme A, and so is the keyboard:
-- choosing B loads A's buttons, but stays B in the menu and the save.
for context, set_scheme in pairs({ foot = 0x8216F768, drive = 0x8216F9E8 }) do   -- (scheme)
  wml.hook(set_scheme, function(ctx)
    local scheme = ctx:r(3) & 0xFFFFFFFF
    if scheme == 1 then ctx:set_r(3, 0) end
    ctx:call_original()
    if scheme == 1 then
      wml.write_u32(SCHEME[context], 1)
      ctx:set_r(3, 1)   -- some callers go on using it
    end
  end)
end

-- The camera turns differently while sprinting in the game's Scheme B, where
-- the thumb that sprints can't be on the right stick. Not needed here.
wml.hook(0x821696C0, function(ctx)
  local b = u32(SCHEME.foot) == 1
  if b then wml.write_u32(SCHEME.foot, 0) end
  ctx:call_original()
  if b then wml.write_u32(SCHEME.foot, 1) end
end)

-- The game's is_player_in_vehicle, as plain reads (as kbm.cpp does it).
-- Passengers (drug trafficking) and getting in or out count as on foot.
local function driving(player)
  local handle = u32(player + 2496)
  if handle == 0 or u32(player + 3456) ~= 0 or (u8(player + 2569) & 0x10) ~= 0 then return false end
  local state = u32(player + 508)
  if state == 9 or state == 12 then return false end
  local index = handle & 0xFFFF
  if index >= 4096 then return false end
  local object = u32(0x830866C8 + 12 + index * 16)
  return object ~= 0 and u32(object + 68) == handle and u32(object + 72) == 5
end

-- The game's list of open screens: +4 the screens, +12 how many. Among them
-- are "Press A to continue" screens (mission complete or failed, something
-- unlocked) that none of the other checks below notice.
local SCREENS = 0x8281C7EC
local WEAPON_WHEEL = 0x8281C8F0    -- on the list too, but you keep moving

local function open_screen()
  local list, count = u32(SCREENS + 4), u32(SCREENS + 12)
  if list == 0 or count > 64 then return nil end
  for i = 0, count - 1 do
    local screen = u32(list + i * 4)
    if screen ~= 0 and screen ~= WEAPON_WHEEL then return screen end
  end
end

-- Tagging and cracking a safe ask for buttons by name: A has to be A there.
local function in_combo(player)
  return u32(player + 508) == 5 and u32(player + 3700) ~= 0xFFFFFFFF
end

-- A screen, tutorial page, cutscene or the character creator has the buttons.
local function in_menu(player)
  if player == 0 or open_screen() or in_combo(player) then return true end
  if u32(0x839E0DF8) ~= 0 or u32(0x839E0FB0) ~= 0 or u32(0x82FFE434) ~= 0 or u32(0x82FFE43C) ~= 0 then return true end
  if u8(0x8370D991) ~= 0 or u8(0x8370D990) ~= 0 or u32(0x827B04D4) == 1 then return true end
  local tutorial = u32(0x82B8BE88)
  return tutorial ~= 0 and u32(tutorial + 12) == 3
end

-- The keyboard and mouse arrive here already turned into Scheme A buttons.
-- While one of their keys is down the state is left alone.
local KEYS = { 1, 2, 4, "W", "S", "Q", "E", "R", "F", "C", "Z", "X", "V", "M", "SPACE", "SHIFT", "CTRL",
               "ENTER", "TAB", "BACKSPACE", "ESC", "UP", "DOWN", "LEFT", "RIGHT" }
local function keyboard_used()
  for _, key in ipairs(KEYS) do if wml.key_down(key) then return true end end
  return false
end

local on = true
local keyboard_last = false   -- the last input came from keyboard or mouse
local context = "menu"
local blocked = {}   -- buttons held since before a change; ignored until let go
local epoch = 0      -- added to the packet number: a changed meaning is new input

local function pressed(name, buttons, lt, rt)
  if name == "LT" then return lt >= threshold end
  if name == "RT" then return rt >= threshold end
  return (buttons & BUTTON[name]) ~= 0
end

local function update_context(buttons, lt, rt)
  local player = u32(PLAYER)
  local now = in_menu(player) and "menu" or driving(player) and "drive" or "foot"
  -- The weapon wheel is held open with B: keep driving or walking meanwhile.
  if now == "menu" and context ~= "menu" and player ~= 0 and (buttons & BUTTON.B) ~= 0 then now = context end
  if now == context then return end
  if debug_log then
    wml.log(context .. " -> " .. now .. string.format(" (screen %08X)", open_screen() or 0))
  end
  context = now
  epoch = epoch + 1
  blocked = {}
  -- Accelerate must not become a shot, or a menu's A a jump. Getting into a
  -- car with the throttle already held is fine.
  if now ~= "drive" then
    for _, name in ipairs(LAYOUT.NAMES) do
      if pressed(name, buttons, lt, rt) and name ~= "START" and name ~= "BACK" then blocked[name] = true end
    end
  end
end

local function stick(address)   -- the left stick, -32768 to 32767
  local v = u16(address)
  return v > 9000 and v < 0x10000 - 9000
end

-- The help texts that differ between A and B (patch.lua) change places when
-- the other scheme is chosen.
local STRINGS = 0x83E87D30     -- +8 pairs of hash and text, +12 how many
local CRC_TABLE = 0x832B5060
local shown = { foot = 0, drive = 0 }   -- the scheme the texts are for

local function find_text(key)
  local h = 0
  for i = 1, #key do h = (h >> 8) ~ u32(CRC_TABLE + ((key:byte(i) ~ h) & 0xFF) * 4) end
  local list, count = u32(STRINGS + 8), u32(STRINGS + 12)
  if list == 0 or count == 0 or count > 0x10000 then return 0 end
  for i = h, h + 255 do
    local entry = list + i % count * 8
    if u32(entry + 4) == 0 then return 0 end
    if u32(entry) == h then return u32(entry + 4) end
  end
  return 0
end

local function characters(text)
  local t = {}
  for i = 0, 8191 do
    local c = u16(text + i * 2)
    if c == 0 then return t end
    t[#t + 1] = c
  end
end

local function swap_texts(for_context)
  for key, text_context in pairs(LAYOUT.TEXTS) do
    if text_context == for_context then
      local one, two = find_text(key), find_text(LAYOUT.key_b(key))
      if one ~= 0 and two ~= 0 then
        local a, b = characters(one), characters(two)
        if a and b and #a == #b then
          for i = 1, #a do
            if a[i] ~= b[i] then
              wml.write_u16(one + (i - 1) * 2, b[i])
              wml.write_u16(two + (i - 1) * 2, a[i])
            end
          end
        else
          wml.log(key .. " can't change to the other scheme")
        end
      end
    end
  end
end

local function update_texts()
  if u32(STRINGS + 12) == 0 then return end   -- not loaded yet
  for text_context, was in pairs(shown) do
    local scheme = u32(SCHEME[text_context])
    if scheme ~= was and scheme <= 1 then
      swap_texts(text_context)
      shown[text_context] = scheme
      if debug_log then wml.log(text_context .. ": scheme " .. (scheme == 0 and "A" or "B")) end
    end
  end
end

wml.hook(INPUT_GET_STATE, function(ctx)
  local user, state = ctx:r(3) & 0xFF, ctx:r(5) & 0xFFFFFFFF
  ctx:call_original()
  if state == 0 or (ctx:r(3) & 0xFFFFFFFF) ~= 0 or (user ~= 0 and user ~= 0xFF) then return end
  local buttons, lt, rt = u16(state + 4), u8(state + 6), u8(state + 7)
  update_context(buttons, lt, rt)
  local keys = keyboard_used()
  if keys then keyboard_last = true
  elseif buttons ~= 0 or lt > 40 or rt > 40 or stick(state + 8) or stick(state + 10) then keyboard_last = false end
  for name in pairs(blocked) do
    if not pressed(name, buttons, lt, rt) then blocked[name] = nil; epoch = epoch + 1 end
  end
  if on and not keys then
    local layout = layout_for(context)
    local out, out_lt, out_rt = buttons & ~MAPPED, 0, 0
    for _, name in ipairs(LAYOUT.NAMES) do
      if not blocked[name] then
        local target = layout and layout[name]
        if not target then
          -- menu or Scheme C: every button is itself
          if name == "LT" then out_lt = math.max(out_lt, lt)
          elseif name == "RT" then out_rt = math.max(out_rt, rt)
          else out = out | (buttons & BUTTON[name]) end
        else
          -- A trigger standing for a trigger keeps how far it is pulled.
          local pull = name == "LT" and lt or name == "RT" and rt or 255
          if pressed(name, buttons, lt, rt) then
            out = out | target.buttons
            if target.lt then out_lt = math.max(out_lt, pull) end
            if target.rt then out_rt = math.max(out_rt, pull) end
          end
        end
      end
    end
    wml.write_u16(state + 4, out & 0xFFFF)
    wml.write_u8(state + 6, out_lt)
    wml.write_u8(state + 7, out_rt)
  end
  wml.write_u32(state, (u32(state) + epoch) & 0xFFFFFFFF)
end)

-- Texts such as "Press A to replace ..." over a dropped weapon ask which button
-- an action has, and get the one to press in the chosen layout. Keyboard icons
-- are drawn over the game's own buttons, so for the keyboard the answer stays.
local BUTTON_ICON = 0x8216EF70     -- (action) -> its button for texts, "<btn A>"
local ACTION_BUTTON = 0x829CC818   -- + action * 16: number of its button
local BUTTON_TEXT = 0x827B03A0     -- + number * 12: the text for it
local NUMBERS = { [0] = "A", "B", "X", "Y", "LB", "RB", "LT", "RT" }
local NUMBER_OF = {}
for number, name in pairs(NUMBERS) do NUMBER_OF[name] = number end

wml.hook(BUTTON_ICON, function(ctx)
  local action = ctx:r(3) & 0xFFFFFFFF
  ctx:call_original()
  if not on or keyboard_last then return end
  local layout = layout_for(action <= 14 and "foot" or action >= 17 and action <= 31 and "drive")
  local name = layout and NUMBERS[u32(ACTION_BUTTON + action * 16)]
  local press = name and LAYOUT.press_for(layout, name)
  if press then ctx:set_r(3, u32(BUTTON_TEXT + NUMBER_OF[press] * 12)) end
end)

wml.on_frame(function()
  update_texts()
  if wml.key_pressed(toggle_key) then
    on = not on
    epoch = epoch + 1
    wml.log(on and "layout on" or "layout off")
  end
end)

wml.log("ready: Scheme A and B in the options are this mod's; " .. toggle_key .. " switches the layout off and on")
