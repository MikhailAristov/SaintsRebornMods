-- Mission Checkpoints. Remembers where you were when you came near a mission's
-- GPS target, and on a later attempt can put you there.
local u8, u16, u32, f32 = wml.read_u8, wml.read_u16, wml.read_u32, wml.read_f32
local DRIVES = dofile(wml.mod_folder .. "/drives.lua")

local KEY       = tostring(wml.setting("key", "K"))
local GAMEPAD   = wml.setting("gamepad", true)
local DISTANCE  = wml.setting("distance", 300)
local debug_log = wml.setting("debug", false)
local WORTH_IT  = 400      -- shorter ways than this aren't offered

local WAYPOINT_ADD    = 0x824E1870  -- script function waypoint_add
local WAYPOINT_REMOVE = 0x824E1998  -- script function waypoint_remove
local SCRIPT_TEXT     = 0x824EFD70  -- (script, argument) -> text
local HASH_NAME       = 0x82637B58  -- (text, 0)
local FIND_NAVPOINT   = 0x824C12D0  -- (hash) -> navpoint, +4 position
local START           = 0x82212728  -- (hash): starts a mission, retries too
local FAIL_OR_PASS    = 0x82215360  -- (passed?, reason): the end is near
local END             = 0x82212BB0  -- (hash, passed?, reason)
local UPDATE          = 0x82214580  -- (): mission state machine, every update
local LOAD_AREA       = 0x82510520  -- (position*, 0, 0)
local MOVE_PLAYER     = 0x82481000  -- (player, position*, orientation*): with vehicle, or the crew on foot
local MESSAGE         = 0x82367568  -- (UTF-16 text*, f1 = seconds)
local INPUT_GET_STATE = 0x82788EC4  -- (user, flags, state*)

local PLAYER  = 0x8309ABEC          -- *: the player
local OBJECTS = 0x830866C8          -- +12: object, 16 bytes apart, by handle & 0xFFFF
local SLOT    = 0x82B3106C          -- *: the running mission, 0 = none
local STATE, RUNNING = 0x82B31080, 4

-- Objects: +20 position, +32 orientation (right, up, forward)
local HANDLE, ACTION, HIT_POINTS, VEHICLE = 68, 508, 1912, 2496
local CREW_COUNT, CREW, CREW_SIZE = 2096, 2100, 20
local DEAD, GETTING_IN, GETTING_OUT = 8, 9, 12

local function debug(text) if debug_log then wml.log(text) end end

-- Calls a game function. A table is put on the stack and passed as a pointer:
-- numbers as floats, a "text" as UTF-16.
local function call(ctx, fn, args, seconds)
  local r1, saved, f1 = ctx:r(1), {}, ctx:f(1)
  for i = 3, 10 do saved[i] = ctx:r(i) end
  local buffer = (r1 & 0xFFFFFFFF) - 0x800
  for i, arg in ipairs(args) do
    if type(arg) == "table" then
      if arg.text then
        for n = 1, #arg.text do wml.write_u16(buffer + (n - 1) * 2, arg.text:byte(n)) end
        wml.write_u16(buffer + #arg.text * 2, 0)
      else
        for n, value in ipairs(arg) do wml.write_f32(buffer + (n - 1) * 4, value) end
      end
      arg, buffer = buffer, buffer + 0x200
    end
    ctx:set_r(2 + i, arg)
  end
  if seconds then ctx:set_f(1, seconds) end
  ctx:set_r(1, r1 - 0x6000)
  ctx:call(fn)
  local result = ctx:r(3) & 0xFFFFFFFF
  ctx:set_r(1, r1)
  for i = 3, 10 do ctx:set_r(i, saved[i]) end
  ctx:set_f(1, f1)
  return result
end

local function say(ctx, text) call(ctx, MESSAGE, { { text = text } }, 6.0) end

local function object(handle)
  local index = handle & 0xFFFF
  if handle == 0 or index >= 4096 then return nil end
  local o = u32(OBJECTS + 12 + index * 16)
  if o ~= 0 and u32(o + HANDLE) == handle then return o end
end

local function in_menu()
  if u32(0x839E0DF8) ~= 0 or u32(0x839E0FB0) ~= 0 or u32(0x82FFE434) ~= 0 or u32(0x82FFE43C) ~= 0 then return true end
  return u8(0x8370D991) ~= 0 or u8(0x8370D990) ~= 0 or u32(0x827B04D4) == 1
end

local function position(o) return { f32(o + 20), f32(o + 24), f32(o + 28) } end

local function gap(a, b)
  local x, z = a[1] - b[1], a[3] - b[3]
  return math.sqrt(x * x + z * z)
end

-- Places reached: "<mission> <target>#<nth use>" -> { x, y, z, facing x, z,
-- attempt }. Kept in a file so they outlast the game being closed.
local FILE = wml.mod_folder .. "/reached.txt"
local reached = {}
local attempt = 1

local function load_reached()
  local file = io.open(FILE, "r")
  if not file then return end
  for line in file:lines() do
    local key, rest = line:match("^(%x+ [%w_]+#%d+) (.+)$")
    local n = {}
    for word in (rest or ""):gmatch("%S+") do n[#n + 1] = tonumber(word) end
    if key and #n == 5 then
      n.attempt = 0
      reached[key] = n
    end
  end
  file:close()
end

local function save_reached()
  local file, why = io.open(FILE, "w")
  if not file then return wml.log("can't save the drives: " .. tostring(why)) end
  for key, p in pairs(reached) do
    file:write(string.format("%s %.2f %.2f %.2f %.4f %.4f\n", key, p[1], p[2], p[3], p[4], p[5]))
  end
  file:close()
end

load_reached()

local target       -- the drive under way: key, position, drive, far, offered, wait
local uses = {}    -- how often each target was set in this attempt
local ending = false

local function new_attempt()
  attempt = attempt + 1
  target, uses, ending = nil, {}, false
end

local function remember(player, why)
  local vehicle = object(u32(player + VEHICLE))
  if target.drive.car and not vehicle then return end
  local o = vehicle or player
  local p = position(o)
  local x, z = f32(o + 56), f32(o + 64)
  local length = math.sqrt(x * x + z * z)
  if length < 0.1 then return end  -- standing on its nose: next update
  p[4], p[5], p.attempt = x / length, z / length, attempt
  reached[target.key] = p
  save_reached()
  debug(why .. " " .. target.key)
end

local function alive(player) return player ~= 0 and f32(player + HIT_POINTS) > 0 and u32(player + ACTION) ~= DEAD end

wml.hook(WAYPOINT_ADD, function(ctx)
  local record = u32(SLOT)
  local text = call(ctx, SCRIPT_TEXT, { ctx:r(3), 0xFFFFFFFF })
  local name = {}
  while text ~= 0 and #name < 64 do
    local c = u8(text + #name)
    if c == 0 then break end
    name[#name + 1] = string.char(c)
  end
  name = table.concat(name)
  target = nil
  local drive = DRIVES[name]
  if record ~= 0 and drive then
    local navpoint = call(ctx, FIND_NAVPOINT, { call(ctx, HASH_NAME, { text, 0 }) })
    if navpoint ~= 0 then
      uses[name] = (uses[name] or 0) + 1
      target = { key = string.format("%08X %s#%d", u32(record), name, uses[name]), drive = drive, wait = 0,
                 position = { f32(navpoint + 4), f32(navpoint + 8), f32(navpoint + 12) } }
      debug("target " .. target.key .. (reached[target.key] and " (reached before)" or ""))
    end
  end
  ctx:call_original()
end)

wml.hook(WAYPOINT_REMOVE, function(ctx)
  if target and target.drive.area and not reached[target.key] and not ending then
    local player = u32(PLAYER)
    if u32(STATE) == RUNNING and alive(player) then remember(player, "entered the area of") end
  end
  target = nil
  ctx:call_original()
end)

wml.hook(START, function(ctx)
  if u32(SLOT) == 0 then new_attempt() end
  ctx:call_original()
end)

wml.hook(FAIL_OR_PASS, function(ctx)
  ending = true
  ctx:call_original()
end)

wml.hook(END, function(ctx)
  local record, hash, passed = u32(SLOT), ctx:r(3) & 0xFFFFFFFF, (ctx:r(4) & 0xFF) ~= 0
  if record ~= 0 and u32(record) == hash then
    if passed then
      local mission, forgotten = string.format("%08X ", hash), false
      for key in pairs(reached) do
        if key:sub(1, 9) == mission then reached[key], forgotten = nil, true end
      end
      if forgotten then save_reached() end
    end
    new_attempt()
  end
  ctx:call_original()
end)

local pressed = 0  -- frames the wish to skip stays valid
wml.on_frame(function()
  if wml.key_pressed(KEY) then pressed = 10 elseif pressed > 0 then pressed = pressed - 1 end
end)

if GAMEPAD then
  local BOTH_STICKS = 0x00C0
  local since
  local ok, why = pcall(wml.hook, INPUT_GET_STATE, function(ctx)
    local user, state = ctx:r(3) & 0xFF, ctx:r(5) & 0xFFFFFFFF
    ctx:call_original()
    if state == 0 or (ctx:r(3) & 0xFFFFFFFF) ~= 0 or (user ~= 0 and user ~= 0xFF) then return end
    if (u16(state + 4) & BOTH_STICKS) ~= BOTH_STICKS then
      since = nil
    elseif not since then
      since = os.clock()
    elseif since > 0 and os.clock() - since >= 0.5 then
      since, pressed = -1, 10  -- once per hold
    end
  end)
  if not ok then
    GAMEPAD = false
    wml.log("no gamepad shortcut: " .. tostring(why))
  end
end

-- Why the player can't be moved right now, or nil. Anyone left behind would
-- count as abandoned and fail the mission.
local function obstacle(player)
  local vehicle = u32(player + VEHICLE)
  if target.drive.car and vehicle == 0 then return "Get in the vehicle first." end
  for i = 0, math.min(u32(player + CREW_COUNT), 12) - 1 do
    local friend = object(u32(player + CREW + i * CREW_SIZE))
    if friend and f32(friend + HIT_POINTS) > 0 and u32(friend + VEHICLE) ~= vehicle then
      return "Wait for your crew first."
    end
  end
end

local function skip(ctx, player, place)
  local x, z = place[4], place[5]
  local spot = { place[1], place[2] + 0.3, place[3] }
  call(ctx, LOAD_AREA, { spot, 0, 0 })
  call(ctx, MOVE_PLAYER, { player, spot, { z, 0, -x, 0, 1, 0, x, 0, z } })
  wml.log("skipped the drive to " .. target.key)
end

local HINT = GAMEPAD and "Press " .. KEY .. " or hold both sticks in to skip this drive."
             or "Press " .. KEY .. " to skip this drive."
local HINT_AFTER = 150  -- updates; the mission's own text comes first

local function step(ctx)
  local player = u32(PLAYER)
  if u32(SLOT) == 0 or u32(STATE) ~= RUNNING or ending or not alive(player) or in_menu() then return end
  local here, place = position(player), reached[target.key]
  if not place then
    if gap(here, target.position) > DISTANCE then
      target.far = true
    elseif target.far then
      remember(player, "reached")
    end
    return
  end
  if place.attempt == attempt or gap(here, place) < WORTH_IT then return end
  target.wait = target.wait + 1
  if target.wait == HINT_AFTER then say(ctx, HINT) end
  local action = u32(player + ACTION)
  if pressed == 0 or action == GETTING_IN or action == GETTING_OUT then return end
  pressed = 0
  local why = obstacle(player)
  if why then return say(ctx, why) end
  skip(ctx, player, place)
end

wml.hook(UPDATE, function(ctx)
  ctx:call_original()
  if target then
    local ok, why = pcall(step, ctx)
    if not ok then
      target = nil
      wml.log("drive can't be skipped: " .. tostring(why))
    end
  end
end)
