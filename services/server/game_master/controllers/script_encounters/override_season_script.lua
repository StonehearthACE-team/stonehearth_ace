local OverrideSeasonScript = class()

function OverrideSeasonScript:start(ctx, data)
   local current_override = stonehearth.seasons:get_season_override() or nil

   -- If no data exists just assume it's meant to clear the current override
   if current_override and not data then
      stonehearth.seasons:clear_season_override()
   end

   -- If only a certain specific override should be removed, clear it
   if current_override and data and data.overrides_to_clear then
      for _, override in ipairs(data.overrides_to_clear) do
         if current_override.id == override then
            stonehearth.seasons:clear_season_override()
            break
         end
      end
   end

   -- Apply an override, unless it explicitly states that it shouldn't replace an existing override
   if not current_override and data and data.season or current_override and data and data.season and data.replace_override ~= false then
      stonehearth.seasons:set_season_override(data.season)
   end
end

return OverrideSeasonScript
