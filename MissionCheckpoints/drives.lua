-- The drives that can be skipped, by the name of the GPS target in the mission
-- scripts. "car": the mission needs the vehicle you are in to arrive too.
-- "area": the script drops the target as soon as you enter its district.
--
-- Left out on purpose:
--   chases and escapes: tss01a_fnf, tss02 (police), tss03, tss04_fnf,
--     lc06_church, vk01_church, vk04a_church, vk07_church, vk08_police,
--     wr01_samson, wr05, wr07, wr09
--   against the clock: lc05, lc08_station, lc10, vk02_studio, vk05_store1/2,
--     vk07_king, wr04
--   driving the bulldozer: vk06a_statue
--   too short to matter: the other targets in tss01a and vk01
return {
  tss01a_fb_gps         = {},              -- dropping off Troy
  tss02_docks_gps       = {},
  saintsrow_church1_gps = {},              -- tss02, after the police are gone
  tss04_gps             = {},
  lc01_l2_gps           = {},
  lc01_l3_gps           = {},
  lc02_gps              = {},
  lc04_gps              = { car = true },  -- the truck
  lc06_club_gps         = {},
  lc08_garage_gps       = { car = true },  -- there, and back at the end
  lc09_mansion_gps      = {},
  vk01_car_gps          = {},
  vk02_samson_gps       = { car = true },  -- Aisha's car
  vk03a_redlight_gps    = { area = true },
  vk03a_brothel_gps     = {},
  vk04a_police_gps      = {},
  vk05_studio_gps       = {},
  vk05_studio2_gps      = { car = true },  -- the limo
  vk05_condo_gps        = { car = true },  -- the limo, with Tanya
  vk06a_stores_gps      = {},
  vk06a_bowling_gps     = {},
  vk06a_bulldozer_gps   = {},
  vk08_hideout1_gps     = { car = true },
  vk08_hideout2_gps     = { car = true },
  vk08_hideout3_gps     = { car = true },
  vk09_impressions_gps  = { car = true },  -- King's car
  vk09_penthouse_gps    = { car = true },
  wr01_truck2_gps       = {},
  wr02_race_gps         = { car = true },
  wr03_donnie_gps       = {},
  wr06_pool_gps         = {},
  wr08_convoy_gps       = { car = true },  -- Julius's car
}
