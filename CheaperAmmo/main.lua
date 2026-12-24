-- Cheaper Ammo: buying a gun you already own at Friendly Fire is the game's
-- way to buy ammo. This gives that purchase its own price and amount.

local price_percent = math.max(0, wml.setting("price_percent", 10))
local magazines     = math.max(1, math.floor(wml.setting("magazines", 5)))
local debug_log     = wml.setting("debug", false)

-- Weapon store functions; r3 = the store.
local STORE_INPUT    = 0x82308F90  -- menu input: "can you afford it", the question
local STORE_REFRESH  = 0x82309D98  -- shows the selected gun's price and your ammo
local STORE_PURCHASE = 0x8230AA88  -- gives the gun or ammo, takes the cash
local STORE_ROUNDS   = 0x8230ACE8  -- (store, row, page) -> rounds a purchase gives

local PLAYER = 0x8309ABEC          -- *: the player
local PLAYER_CASH, PLAYER_INVENTORY = 2320, 2324
-- Store: +12 byte, 1 = your crib's weapon cache (free); +564 page; then per
-- page: +576 selected row, +584 list of weapon infos.
local S_CACHE, S_PAGE, S_ROW, S_LIST = 12, 564, 576, 584
-- Weapon info: +32 item info, +100 ammo type (0 bullet, 1 projectile,
-- 2 thrown, 3 melee), +104 u16 magazine size, +106 u16 most rounds in reserve.
local W_ITEM, W_AMMO_TYPE, W_MAGAZINE, W_MAX = 32, 100, 104, 106
local ITEM_PRICE = 52
-- Ammo: +8 weapon info, +16 rounds in the magazine, +20 in reserve.
local A_WEAPON, A_ROUNDS, A_RESERVE = 8, 16, 20

local u8, u16, u32 = wml.read_u8, wml.read_u16, wml.read_u32
local function s32(address)
  local v = u32(address)
  return v >= 0x80000000 and v - 0x100000000 or v
end

local function weapon_at(store, page, row)
  local list = u32(store + S_LIST + page * 4)
  return list ~= 0 and u32(list + row * 4) or 0
end

local function selected_weapon(store)
  local page = u32(store + S_PAGE)
  return weapon_at(store, page, u32(store + S_ROW + page * 4))
end

-- The ammo record of this exact gun in the player's inventory (a ring of
-- items: +0 next, +16 ammo), or nil. Thrown and melee weapons don't count:
-- buying those already is buying the thing itself.
local function owned_ammo(weapon)
  if weapon == 0 or u32(weapon + W_AMMO_TYPE) > 1 then return nil end
  local player = u32(PLAYER)
  if player == 0 then return nil end
  local first = u32(player + PLAYER_INVENTORY)
  local item = first
  for _ = 1, 64 do
    if item == 0 then return nil end
    local ammo = u32(item + 16)
    if ammo ~= 0 and u32(ammo + A_WEAPON) == weapon then return ammo end
    item = u32(item)
    if item == first then return nil end
  end
end

local active = false     -- all hooks are in: never show one price and charge another
local swapped = {}       -- item info -> true while it holds the ammo price
local buying_new = nil   -- weapon info of a new gun while its purchase runs

-- Runs the game's function with the ammo price in place of the selected gun's
-- price, if the player owns that gun. The input and purchase functions call
-- the refresh themselves, so a price already swapped is left alone.
local function with_ammo_price(ctx, store)
  local weapon = selected_weapon(store)
  if not active or u8(store + S_CACHE) ~= 0 or not owned_ammo(weapon) then
    return ctx:call_original()
  end
  local item = u32(weapon + W_ITEM)
  if item == 0 or swapped[item] then return ctx:call_original() end
  local price = s32(item + ITEM_PRICE)
  if price <= 0 then return ctx:call_original() end
  swapped[item] = true
  wml.write_u32(item + ITEM_PRICE, math.floor(price * price_percent / 100 + 0.5))
  ctx:call_original()
  wml.write_u32(item + ITEM_PRICE, price)
  swapped[item] = nil
end

local function on_price(ctx) with_ammo_price(ctx, ctx:r(3) & 0xFFFFFFFF) end

local function on_purchase(ctx)
  local store = ctx:r(3) & 0xFFFFFFFF
  local weapon = selected_weapon(store)
  local ammo = owned_ammo(weapon)
  if not ammo then
    -- The game adds the gun first and asks for the rounds afterwards.
    buying_new = weapon
    ctx:call_original()
    buying_new = nil
    return
  end
  local player = u32(PLAYER)
  local cash, rounds = s32(player + PLAYER_CASH), s32(ammo + A_ROUNDS) + s32(ammo + A_RESERVE)
  with_ammo_price(ctx, store)
  if debug_log then
    wml.log(string.format("ammo bought: %d rounds for $%.2f",
      s32(ammo + A_ROUNDS) + s32(ammo + A_RESERVE) - rounds, (cash - s32(player + PLAYER_CASH)) / 100))
  end
end

local function on_rounds(ctx)
  local store, row, page = ctx:r(3) & 0xFFFFFFFF, ctx:r(4) & 0xFFFFFFFF, ctx:r(5) & 0xFFFFFFFF
  ctx:call_original()
  if not active or u8(store + S_CACHE) ~= 0 then return end
  local weapon = weapon_at(store, page, row)
  if weapon == buying_new then return end
  local ammo = owned_ammo(weapon)
  if not ammo then return end
  local magazine = u16(weapon + W_MAGAZINE)
  if magazine <= 1 then return end
  -- What still fits: a full magazine and a full reserve.
  local room = u16(weapon + W_MAX) + magazine - s32(ammo + A_RESERVE) - s32(ammo + A_ROUNDS)
  ctx:set_r(3, math.max(0, math.min(magazine * magazines, room)))
end

local ok, why = pcall(function()
  wml.hook(STORE_PURCHASE, on_purchase)
  wml.hook(STORE_INPUT, on_price)
  wml.hook(STORE_REFRESH, on_price)
  wml.hook(STORE_ROUNDS, on_rounds)
end)
active = ok
wml.log(ok and string.format("ammo costs %g%% of the gun's price for %d magazines", price_percent, magazines)
  or "off, the store keeps its own prices: " .. tostring(why))
