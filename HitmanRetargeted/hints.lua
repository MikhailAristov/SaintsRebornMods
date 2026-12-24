-- What the hit list says about each target. Used by patch.lua and main.lua.
--   list, name   the hit list's table and the target's name in it
--   district     a name from districts.xtbl (shown if the text is missing,
--                for example in another language)
--   text         the wording to show instead of the district's name
-- Targets not listed keep the game's hint, which is right.
local H = {}

H.targets = {
  { list = "lc", name = "Julia",     district = "Museum" },
  { list = "lc", name = "Theresa",   district = "Barrio", text = "Barrio (night)" },
  { list = "lc", name = "Tina",      district = "Museum" },
  { list = "lc", name = "John",      text = "Police roadblocks" },
  { list = "vk", name = "Dick",      district = "Downtown", text = "Downtown (night)" },
  { list = "vk", name = "Don",       district = "Red Light", text = "Red Light (night)" },
  { list = "vk", name = "Hank",      district = "Truck Yard" },
  { list = "vk", name = "Louise",    district = "High End Retail", text = "High End Retail (day)" },
  { list = "wr", name = "Jackie",    text = "Emergency calls" },
  { list = "wr", name = "Alan",      district = "Race Track", text = "Arena (night)" },
  { list = "wr", name = "Charles",   district = "High End Retail" },
  { list = "wr", name = "Bucky",     district = "Race Track", text = "Arena (night)" },
  { list = "wr", name = "Bill",      text = "Most wanted" },
}

-- Without the spawn changes these hints are only right somewhere else.
H.unfixed = {
  { list = "lc", name = "Chris",     district = "Barrio", text = "Barrio (day)" },
  { list = "wr", name = "Roxanne",   district = "Museum" },
  { list = "wr", name = "Juan",      district = "Museum" },
}

function H.load()
  local out = {}
  for _, t in ipairs(H.targets) do out[#out + 1] = t end
  if not wml.setting("fix_spawns", true) then
    for _, t in ipairs(H.unfixed) do out[#out + 1] = t end
  end
  return out
end

-- The key of a target's wording in US_Strings.txt.
function H.key(t) return "HITMAN_RETARGETED_" .. t.list:upper() .. "_" .. t.name:upper() end

return H
