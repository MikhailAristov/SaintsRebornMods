-- Activity Retry. The game's "failed" screen can offer a retry, but activities
-- don't ask for one. This asks, then goes back to the start and starts again.
local u8, u32, f32 = wml.read_u8, wml.read_u32, wml.read_f32
local debug_log = wml.setting("debug", false)

local START       = 0x82212728  -- (hash): starts a mission or activity
local UPDATE      = 0x82214580  -- (): mission state machine, every update
local FAIL_SCREEN = 0x822A7400  -- (screen, icon, 3 texts, r8 = on dismiss, r9 = on retry)
local ON_RETRY    = 0x82211FC0  -- (retry?): what missions put in r9
local ON_DISMISS  = 0x82211F18  -- (): what activities put in r8
local LOAD_AREA   = 0x82510520  -- (position*, 0, 0)
local MOVE_PLAYER = 0x82481000  -- (player, position*, orientation*): with the vehicle
local LEAVE_CAR   = 0x8257B8E0  -- (request*): out of the vehicle at once
local FIND_TEXT   = 0x8251F318  -- (texts, hash of the key) -> text, or 0

local PLAYER    = 0x8309ABEC    -- *: the player
local SLOT      = 0x82B3106C    -- *: the running mission or activity, 0 = none
local STATE     = 0x82B31080    -- 0 = nothing running
local ACTIVITY  = 0x82B23B2C    -- *: the active activity's object
local CANCELLED = 0x82B30F3A    -- byte: the player cancelled
local REPLAY    = 0x8370DB31    -- byte: replayed from the crib
local TEXTS     = 0x83E87D30
local CRC_TABLE = 0x832B5060
local QUESTION  = 0x8281CE54    -- *: the text of the "Confirm restart" question
local TYPE, IS_ACTIVITY = 44, 1

-- Player: +20 position, +32 orientation (9 floats)
local ACTION, HIT_POINTS, VEHICLE = 508, 1912, 2496
local DEAD, GETTING_IN, GETTING_OUT = 8, 9, 12

local function debug(text) if debug_log then wml.log(text) end end

-- Calls a game function. A table is put on the stack and passed as a pointer.
local function call(ctx, fn, args)
  local r1, saved, f1 = ctx:r(1), {}, ctx:f(1)
  for i = 3, 10 do saved[i] = ctx:r(i) end
  local buffer = (r1 & 0xFFFFFFFF) - 0x400
  for i, arg in ipairs(args) do
    if type(arg) == "table" then
      for n, value in ipairs(arg) do wml.write_u32(buffer + (n - 1) * 4, value) end
      arg, buffer = buffer, buffer + 0x40
    end
    ctx:set_r(2 + i, arg)
  end
  ctx:set_r(1, r1 - 0x6000)
  ctx:call(fn)
  local result = ctx:r(3) & 0xFFFFFFFF
  ctx:set_r(1, r1)
  for i = 3, 10 do ctx:set_r(i, saved[i]) end
  ctx:set_f(1, f1)
  return result
end

local function words(address, count)
  local t = {}
  for i = 1, count do t[i] = u32(address + (i - 1) * 4) end
  return t
end

local function in_menu()
  if u32(0x839E0DF8) ~= 0 or u32(0x839E0FB0) ~= 0 or u32(0x82FFE434) ~= 0 or u32(0x82FFE43C) ~= 0 then return true end
  return u8(0x8370D991) ~= 0 or u8(0x8370D990) ~= 0 or u32(0x827B04D4) == 1
end

local start             -- the last activity: hash, position, facing, in_vehicle
local offered = false   -- the screen on display has our retry
local job               -- a retry on its way
local starting = false  -- the START call is ours

-- Where the player stands when an activity begins.
wml.hook(START, function(ctx)
  local busy = u32(SLOT) ~= 0
  ctx:call_original()
  if starting or busy then return end
  if job then job = nil; wml.log("something else started, retry dropped") end
  start = nil
  local record, player = u32(SLOT), u32(PLAYER)
  if record == 0 or player == 0 or u32(record + TYPE) ~= IS_ACTIVITY or u8(REPLAY) ~= 0 then return end
  start = { hash = u32(record), position = words(player + 20, 3), facing = words(player + 32, 9),
            in_vehicle = u32(player + VEHICLE) ~= 0 }
  debug(string.format("activity %08X started", start.hash))
end)

-- The question warns about lost weapons and respect. A retry here takes nothing
-- away, so the game's unused text for activities is reworded and shown.
local function hash(key)
  local h = 0
  for i = 1, #key do h = (h >> 8) ~ u32(CRC_TABLE + ((key:byte(i) ~ h) & 0xFF) * 4) end
  return h
end

local WORDING = "Start this activity again from the beginning?"
local activity_question, mission_question

local function show_question(ctx, for_activity)
  if not mission_question then
    mission_question = u32(QUESTION)
    local text = call(ctx, FIND_TEXT, { TEXTS, hash("HUD_RETRY_ACTIVITY_MESSAGE_FULL") })
    if text ~= 0 then
      local length = 0
      while length < 200 and wml.read_u16(text + length * 2) ~= 0 do length = length + 1 end
      if length >= #WORDING then
        for i = 1, #WORDING do wml.write_u16(text + (i - 1) * 2, WORDING:byte(i)) end
        wml.write_u16(text + #WORDING * 2, 0)
      end
      activity_question = text
    end
  end
  local text = for_activity and activity_question or mission_question
  if text ~= 0 then wml.write_u32(QUESTION, text) end
end

-- For activities only note the answer: the mission code would go back to a
-- saved state. The game calls ON_DISMISS itself after either answer.
wml.hook(ON_RETRY, function(ctx)
  if not offered then return ctx:call_original() end
  offered = false
  if (ctx:r(3) & 0xFF) ~= 0 then
    job = { step = "wait", ready = 0, updates = 0 }
    debug("retry chosen")
  end
end)

-- True when nothing is going on and the player can be moved.
local function idle(player)
  if player == 0 or u32(SLOT) ~= 0 or u32(STATE) ~= 0 or u32(ACTIVITY) ~= 0 or in_menu() then return false end
  local action = u32(player + ACTION)
  return f32(player + HIT_POINTS) > 0 and action ~= DEAD and action ~= GETTING_IN and action ~= GETTING_OUT
end

local WAIT, SETTLE, GIVE_UP = 45, 30, 5400  -- updates

local function go_back(ctx, player)
  call(ctx, LOAD_AREA, { start.position, 0, 0 })
  call(ctx, MOVE_PLAYER, { player, start.position, start.facing })
end

local function step(ctx)
  local player = u32(PLAYER)
  job.updates = job.updates + 1
  if job.updates > GIVE_UP then
    wml.log("retry given up at step " .. job.step)
    job = nil
    return
  end
  job.ready = idle(player) and job.ready + 1 or 0
  if job.ready < (job.step == "wait" and WAIT or SETTLE) then return end
  job.ready = 0
  local on_foot = u32(player + VEHICLE) == 0

  if job.step == "wait" then
    go_back(ctx, player)
    job.step = (on_foot or start.in_vehicle) and "start" or "leave car"
  elseif job.step == "leave car" then
    if on_foot then
      go_back(ctx, player)
      job.step = "start"
    else
      -- human, seat (any), time, 0, velocity (3), 0, flags: at once
      call(ctx, LEAVE_CAR, { { player, 0xFFFFFFFF, 0, 0, 0, 0, 0, 0, 0x40000000 } })
    end
  else
    starting = true
    call(ctx, START, { start.hash })
    starting = false
    if u32(SLOT) == 0 then
      wml.log("the activity did not start again; walk into its marker instead")
    else
      wml.log(string.format("activity %08X restarted", start.hash))
    end
    job = nil
    return
  end
  debug("next step: " .. job.step)
end

wml.hook(UPDATE, function(ctx)
  ctx:call_original()
  if job then
    local ok, why = pcall(step, ctx)
    if not ok then
      job, starting = nil, false
      wml.log("retry stopped: " .. tostring(why))
    end
  end
end)

-- Last, so that a retry is only offered if everything above is in place.
wml.hook(FAIL_SCREEN, function(ctx)
  local dismiss, retry = ctx:r(8) & 0xFFFFFFFF, ctx:r(9) & 0xFFFFFFFF
  offered = start ~= nil and dismiss == ON_DISMISS and retry == 0 and u8(CANCELLED) == 0
  if offered then
    ctx:set_r(9, ON_RETRY)
    debug("offering a retry")
  end
  show_question(ctx, offered)
  ctx:call_original()
end)
