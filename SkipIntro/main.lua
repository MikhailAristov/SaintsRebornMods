-- Skip Intro Videos: the THQ and Volition logos are never started.
--
-- The boot loop (sub_82186F08) starts the THQ logo (sub_822826B0), then
-- sub_822827B0 waits for each video to end. No video playing counts as ended,
-- so not starting them is enough. sub_822826B0 itself has to run: it also
-- starts the profile check (sub_821FEBC0) that the legal screen waits for.

local PLAY_VIDEO = 0x821FB318  -- (path, player, bool); menu videos use it too
local LOGOS = {
  [0x8205E09C] = "logo_thq_hd.bik",
  [0x8205E0B8] = "logo_volition_hd.bik",
}

local ok, err = pcall(wml.hook, PLAY_VIDEO, function(ctx)
  local logo = LOGOS[ctx:r(3) & 0xFFFFFFFF]
  if logo then
    wml.log("skipped " .. logo)
  else
    ctx:call_original()
  end
end)
if not ok then wml.log("the intro videos will play: " .. tostring(err)) end
