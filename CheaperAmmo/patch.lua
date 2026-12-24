-- The store's question for a gun you already own has its own text; the game's
-- wording doesn't say that you are buying ammo.
local function utf16(s) return (s:gsub(".", "%0\0")) end
local KEY = "WEAPONSTORE_TEXT_CONFIRM_PURCHASE_AMMO_FULL="
local OLD = utf16(KEY .. 'Do you wish to purchase the "%s" for %s?')
local NEW = utf16(KEY .. 'Do you wish to purchase ammo for the "%s" for %s?')

for _, pack in ipairs({ "misc.vpp_xbox2", "misc2.vpp_xbox2" }) do
  local text = wml.packfile_read(pack, "US_Strings.txt")
  local first, last = (text or ""):find(OLD, 1, true)
  if first then
    wml.packfile_write(pack, "US_Strings.txt", text:sub(1, first - 1) .. NEW .. text:sub(last + 1))
    wml.log(pack .. ": ammo question reworded")
  else
    wml.log(pack .. ": ammo question not found, text left as it is")
  end
end
