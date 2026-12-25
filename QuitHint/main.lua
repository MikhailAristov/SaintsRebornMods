-- Quit Hint. Tagging and cracking a safe can be cancelled like any activity,
-- but the game never says so. This keeps a line on the screen that does.
local u8, u16, u32 = wml.read_u8, wml.read_u16, wml.read_u32
local debug_log = wml.setting("debug", false)

local UPDATE       = 0x82214580  -- (): mission state machine, every update
local SHOW_TEXT    = 0x822E5178  -- (UTF-16 text*, options*) -> message, 0 = no room
local REMOVE_TEXT  = 0x822E6838  -- (message, fade out?)
local BUTTON_ICON  = 0x8216EF70  -- (action) -> its button for texts, "<btn Down>"
local CANCEL       = 35          -- the action "act_cancel"

local PLAYER       = 0x8309ABEC  -- *: the player
local MULTIPLAYER  = 0x8370E9F6  -- byte
-- Player: +508 what they are doing, +3696 the kind of button combo (0 tagging,
-- 1 safe), +3700 its step (0 starting, 1 and 2 entering, 3 done), -1 = none
local ACTION, KIND, STEP = 508, 3696, 3700
local COMBO, DONE = 5, 3

-- Messages: 60 of them, by the low 13 bits of the number; +544 the number
local MESSAGES, MESSAGE_SIZE, MESSAGE_COUNT, NUMBER = 0x8301B1B8, 556, 60, 544
-- Options, 8 words: +0 seconds, +8 priority (the game's own texts here have 1
-- or more and stay above), +12 the list (filled in by the game), +28 no sound
local FOREVER, PRIORITY = 0x7F7FFFFF, 0

local message = 0

-- Calls a game function on a free part of the stack.
local function call(ctx, fn, r3, r4)
  local r1, saved = ctx:r(1), {}
  for i = 3, 10 do saved[i] = ctx:r(i) end
  ctx:set_r(3, r3)
  ctx:set_r(4, r4 or 0)
  ctx:set_r(1, r1 - 0x6000)
  ctx:call(fn)
  local result = ctx:r(3) & 0xFFFFFFFF
  ctx:set_r(1, r1)
  for i = 3, 10 do ctx:set_r(i, saved[i]) end
  return result
end

local function in_combo()
  local player = u32(PLAYER)
  return player ~= 0 and u8(MULTIPLAYER) == 0 and u32(player + ACTION) == COMBO
     and u32(player + KIND) <= 1 and u32(player + STEP) < DONE
end

-- The game drops all messages now and then, for example when loading.
local function on_screen()
  local index = message & 0x1FFF
  return message ~= 0 and index < MESSAGE_COUNT
     and u32(MESSAGES + index * MESSAGE_SIZE + NUMBER) == message
end

local function show(ctx)
  local options = (ctx:r(1) & 0xFFFFFFFF) - 0x800
  local text, length = options + 0x20, 0
  local function add(c) wml.write_u16(text + length * 2, c); length = length + 1 end
  local icon = call(ctx, BUTTON_ICON, CANCEL)
  for c in ("To quit, press "):gmatch(".") do add(c:byte()) end
  for i = 0, 31 do
    local c = icon ~= 0 and u16(icon + i * 2) or 0
    if c == 0 then break end
    add(c)
  end
  for c in (" twice."):gmatch(".") do add(c:byte()) end
  add(0)
  for i = 0, 7 do wml.write_u32(options + i * 4, 0) end
  wml.write_u32(options, FOREVER)
  wml.write_u32(options + 8, PRIORITY)
  message = call(ctx, SHOW_TEXT, text, options)
  if debug_log and message ~= 0 then wml.log("hint shown") end
end

wml.hook(UPDATE, function(ctx)
  ctx:call_original()
  if in_combo() then
    if not on_screen() then show(ctx) end
  elseif message ~= 0 then
    if on_screen() then call(ctx, REMOVE_TEXT, message, 0) end
    message = 0
    if debug_log then wml.log("hint removed") end
  end
end)
