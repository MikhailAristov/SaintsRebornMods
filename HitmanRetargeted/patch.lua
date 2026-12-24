-- Hitman Retargeted, file part: the districts and wordings on the hit lists,
-- and the few spawn lists that need to agree with them.
local HINTS = dofile(wml.mod_folder .. "/hints.lua")
local targets = HINTS.load()
local fix_spawns = wml.setting("fix_spawns", true)
local alan_percent = math.max(1, math.min(90, wml.setting("alan_percent", 25)))
local PACKS = { "misc.vpp_xbox2", "misc2.vpp_xbox2" }

local function edit(pack, file, change)
  local old = wml.packfile_read(pack, file)
  if not old then return end
  local new, done, wanted = change(old)
  if done ~= wanted then
    wml.log(string.format("%s %s: only %d of %d changes possible", pack, file, done, wanted))
  end
  if new ~= old then wml.packfile_write(pack, file, new) end
end

-- ---------------------------------------------------------------- hit lists
local function hit_list(list)
  return function(xml)
    local done, wanted = 0, 0
    for _, t in ipairs(targets) do
      if t.list == list and t.district then
        wanted = wanted + 1
        xml = xml:gsub("<Target>.-</Target>", function(block)
          if not block:find("<Target_name>" .. t.name .. "</Target_name>", 1, true) then return nil end
          local new, n = block:gsub("(<Display_District>).-(</Display_District>)", "%1" .. t.district .. "%2")
          done = done + n
          return new
        end)
      end
    end
    return xml, done, wanted
  end
end

-- -------------------------------------------------------------- spawn lists
-- The game goes through an area's groups in order, so the first ones are never
-- crowded out by the others.
local AREAS = {
  ["Airport"]    = { first = "Mail",                                          -- Chris
                     ["Mail"]    = { DayChance = 0.25 } },
  ["Barrio"]     = { ["Hos"]     = { NightChance = 0.25 } },                  -- Theresa
  ["Apartments"] = { first = "Old",
                     ["Old"]     = { DayChance = 0.2, NightChance = 0.2 },    -- Roxanne
                     ["Joggers"] = { DayChance = 0.25, NightChance = 0.15 } }, -- Juan
}

local function spawn_lists(xml)
  local done, wanted = 0, 0
  for area, change in pairs(AREAS) do
    for key in pairs(change) do if key ~= "first" then wanted = wanted + 1 end end
    local _, open = xml:find("<Name>" .. area .. "</Name>%s*<Groups>")
    local close = open and xml:find("</Groups>", open, true)
    if close then
      local body = xml:sub(open + 1, close - 1)
      for name, chances in pairs(change) do
        if name ~= "first" then
          local tag = "<Name>City - Civilian - " .. name .. "</Name>"
          body = body:gsub("%s*<Group>.-</Group>", function(group)
            if not group:find(tag, 1, true) then return nil end
            for field, value in pairs(chances) do
              group = group:gsub("(<" .. field .. ">).-(</" .. field .. ">)", "%1" .. value .. "%2")
            end
            done = done + 1
            return group
          end)
        end
      end
      if change.first then
        local tag, first = "<Name>City - Civilian - " .. change.first .. "</Name>", ""
        body = body:gsub("%s*<Group>.-</Group>", function(group)
          if not group:find(tag, 1, true) then return nil end
          first = first .. group
          return ""
        end)
        body = first .. body
      end
      xml = xml:sub(1, open) .. body .. xml:sub(close)
    end
  end
  return xml, done, wanted
end

-- Sommerset is the only neighborhood without a spawn list, although the
-- Apartments have one.
local function neighborhoods(xml)
  local done = 0
  xml = xml:gsub("<Neighborhood>.-</Neighborhood>", function(hood)
    if not hood:find("<BorderName>Sommerset</BorderName>", 1, true) then return nil end
    if hood:find("<Default_Spawn_Category>", 1, true) then done = 1; return nil end
    local new, n = hood:gsub("(%s*)(<District>)",
      "%1<Default_Spawn_Category>Apartments</Default_Spawn_Category>%1%2", 1)
    done = done + n
    return new
  end)
  return xml, done, 1
end

-- -------------------------------------------------------------------- Alan
local function sports_fans(xml)
  local total = 0
  local from = xml:find("<Variants>", 1, true)
  local to = from and xml:find("</Variants>", from, true)
  if not to then return xml, 0, 1 end
  local body = xml:sub(from, to - 1)
  for v in body:gmatch("<Variant>.-</Variant>") do
    if not v:find("^<Variant>%s*<Name>hitmanvar</Name>") then
      total = total + (tonumber(v:match("<Weight>([%d%.]+)</Weight>")) or 0)
    end
  end
  local weight, done = math.floor(total * alan_percent / (100 - alan_percent) + 0.5), 0
  body = body:gsub("<Variant>.-</Variant>", function(v)
    if not v:find("^<Variant>%s*<Name>hitmanvar</Name>") then return nil end
    local new, n = v:gsub("(<Weight>).-(</Weight>)", "%1" .. weight .. "%2")
    done = done + n
    return new
  end)
  return xml:sub(1, from - 1) .. body .. xml:sub(to), done, 1
end

-- ------------------------------------------------------------------- texts
-- US_Strings.txt: UTF-16, "KEY=Text" lines, then the number of entries on the
-- last line. New keys go before that line and the count goes up by as many.
local function utf16(s) return (s:gsub(".", "%0\0")) end

local function texts(text)
  local lines, wanted, n = "", 0, 0
  for _, t in ipairs(targets) do
    if t.text then
      wanted = wanted + 1
      local key = HINTS.key(t) .. "="
      lines = lines .. "\r\n" .. key .. t.text
      n = n + 1
    end
  end
  local tail = text:sub(-200):gsub("(.)%z", "%1")
  local spaces, count = tail:match("\r\n( *)(%d+)\r\n$")
  if not count then return text, 0, wanted end
  local width = #spaces + #count
  local cut = #text - 2 * (width + 4)   -- up to the line break before the count
  return text:sub(1, cut) .. utf16(lines .. "\r\n" ..
    string.format("%" .. width .. "d", tonumber(count) + n) .. "\r\n"), n, wanted
end

for _, pack in ipairs(PACKS) do
  for _, list in ipairs({ "lc", "vk", "wr" }) do edit(pack, list .. "_hitman01.xtbl", hit_list(list)) end
  if fix_spawns then
    edit(pack, "spawn_info_categories.xtbl", spawn_lists)
    edit(pack, "neighborhoods.xtbl", neighborhoods)
  end
  edit(pack, "US_Strings.txt", texts)
end
for _, pack in ipairs({ "misc.vpp_xbox2", "variants.vpp_xbox2" }) do
  edit(pack, "PD_X_M_sportsFan-01.xtbl", sports_fans)
end
wml.log(fix_spawns and "hints and spawns changed" or "hints changed, spawns left as they are")
