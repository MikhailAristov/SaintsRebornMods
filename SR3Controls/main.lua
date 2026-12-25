-- SR3 Controller Layout: changes the controller state the game reads, so its
-- own Scheme A answers to Saints Row The Third's buttons.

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

local u8, u16, u32 = wml.read_u8, wml.read_u16, wml.read_u32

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
    for name in pairs(layouts.foot) do
      if pressed(name, buttons, lt, rt) and name ~= "START" and name ~= "BACK" then blocked[name] = true end
    end
  end
end

local function stick(address)   -- the left stick, -32768 to 32767
  local v = u16(address)
  return v > 9000 and v < 0x10000 - 9000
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
    local layout = layouts[context]
    local out, out_lt, out_rt = buttons & ~MAPPED, 0, 0
    for name, target in pairs(layouts.foot) do
      if not blocked[name] then
        if layout then target = layout[name] else target = nil end
        if not target then
          -- menu: every button is itself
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

-- "Press A to pick up / replace ..." over a dropped weapon: the game asks which
-- button the action has, and gets the one to press in this layout. The other
-- prompts on foot use Y or the D-pad. Keyboard icons are drawn over the game's
-- own buttons, so for the keyboard the answer stays.
local BUTTON_ICON = 0x8216EF70     -- (action) -> its button for texts, "<btn A>"
local PICK_UP = 2                  -- the action: reload and pick up
local ACTION_BUTTON = 0x829CC818   -- + action * 16: number of its button
local BUTTON_TEXT = 0x827B03A0     -- + number * 12: the text for it
local NUMBERS = { [0] = "A", "B", "X", "Y", "LB", "RB", "LT", "RT" }
local NUMBER_OF = {}
for number, name in pairs(NUMBERS) do NUMBER_OF[name] = number end

wml.hook(BUTTON_ICON, function(ctx)
  local action = ctx:r(3) & 0xFFFFFFFF
  ctx:call_original()
  if action ~= PICK_UP or not on or keyboard_last or context ~= "foot" then return end
  local name = NUMBERS[u32(ACTION_BUTTON + action * 16)]
  local press = name and LAYOUT.press_for(layouts.foot, name)
  if press then ctx:set_r(3, u32(BUTTON_TEXT + NUMBER_OF[press] * 12)) end
end)

wml.on_frame(function()
  if wml.key_pressed(toggle_key) then
    on = not on
    epoch = epoch + 1
    wml.log(on and "layout on" or "layout off")
  end
end)

wml.log("ready: use Scheme A on foot and driving; " .. toggle_key .. " switches the layout off and on")
