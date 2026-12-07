local constants = require 'stonehearth.constants'
local WeightedSet = require 'stonehearth.lib.algorithms.weighted_set'
local rng = _radiant.math.get_default_rng()

local SeasonsService = class()

local DEFAULT_WEATHER = 'stonehearth:weather:sunny'
local CALENDAR_CONSTANTS = radiant.resources.load_json('/stonehearth/data/calendar/calendar_constants.json')
local DAYS_PER_YEAR = CALENDAR_CONSTANTS.days_per_month * CALENDAR_CONSTANTS.months_per_year
local SECONDS_PER_DAY = CALENDAR_CONSTANTS.hours_per_day * CALENDAR_CONSTANTS.minutes_per_hour * CALENDAR_CONSTANTS.seconds_per_minute
local terrain_blocks = radiant.resources.load_json("stonehearth:terrain_blocks", true, false)

function SeasonsService:initialize()
   self._sv = self.__saved_variables:get_data()
   -- log:debug('ACE Seasons getting SV data; Season override: %s', self._sv.season_override)
   if not self._sv._is_initialized then
      self._sv.transition = {
         from = 'default',
         to = 'default',
         t = 1
      }
      self._sv.current_season = nil
      self._sv.season_override = nil
      self._sv.override_transition = nil
      self._sv._is_initialized = true
   end

   self._is_in_transition = false
   self._transition_interval = stonehearth.calendar:set_interval('season transition', constants.seasons.TRANSITION_UPDATE_INTERVAL, function()
      -- log:debug('ACE Seasons updating transition (transition_tick: true); Function: season transition interval; Season override: %s', self._sv.season_override)
      self:_update_transition(true)
   end)
   self._get_seasons_futures = {}

   -- Load our seasons config.
   local biome_uri = stonehearth.world_generation:get_biome_alias()
   if biome_uri then
      self:_load_season_config(biome_uri)
   else
      -- No biome selected yet. Wait for it...
      radiant.events.listen_once(radiant, 'stonehearth:biome_set', function(e)
         self:_load_season_config(e.biome_uri)
      end)
   end
end

function SeasonsService:destroy()
   if self._transition_interval then
      self._transition_interval:destroy()
      self._transition_interval = nil
   end
end

function SeasonsService:get_current_season()
   return self._sv.current_season
end

function SeasonsService:get_current_transition()
   return self._sv.transition
end

function SeasonsService:get_seasons()
   return self:_get_seasons_dict()
end

function SeasonsService:set_season_override(season_id)
   if not self._seasons then
      return false
   end

   local chosen_season = nil
   for _, season in ipairs(self._seasons) do
      if season.id == season_id then
         chosen_season = season
         break
      end
   end
   if not chosen_season then
      return false
   end

   local current_season = self._sv.current_season or chosen_season
   self._sv.season_override = chosen_season
   self._sv.override_transition = {
      from = current_season.id,
      to = chosen_season.id,
      t = current_season.id == chosen_season.id and 1 or 0
   }

   self.__saved_variables:mark_changed()
   -- log:debug('ACE Seasons updating transition (transition_tick: nil); Function: set_season_override(); Season override: %s', self._sv.season_override)
   self:_update_transition()
   return true
end

function SeasonsService:get_season_override()
   return self._sv.season_override
end

function SeasonsService:clear_season_override()
   if not self._sv.season_override then
      return false
   end

   local current_season = self._sv.current_season
   local calendar_season = self:_get_calendar_season()

   self._sv.season_override = nil

   self._sv.override_transition = {
      from = current_season.id,
      to = calendar_season.id,
      t = current_season.id == calendar_season.id and 1 or 0
   }

   self.__saved_variables:mark_changed()

   self:_update_transition()

   return true
end

function SeasonsService:get_season_for_day(day_since_epoch)
   if not self._seasons then
      return nil -- Not loaded yet.
   else
      -- For defining weathers based on overriden season as well
      if self._sv.season_override then
         for _, season in ipairs(self._seasons) do
            if season.id == self._sv.season_override.id then
               -- returning 50% completion (hard number, bad Dani!) to ensure mid-season weather and prevent errors for weighed weathers
               return season, 0.5
            end
         end
      end

      assert(next(self._seasons))
      table.sort(self._seasons, function(a, b)
         return a.start_day < b.start_day
      end)

      for i, season in ipairs(self._seasons) do
         season.end_day = self._seasons[i == #self._seasons and 1 or (i + 1)].start_day
      end

      local day_of_year = 1 + day_since_epoch % DAYS_PER_YEAR
      local season = nil
      local current_season = nil
      for i = #self._seasons, 1, -1 do
         season = self._seasons[i]
         if day_of_year >= season.start_day then
            current_season = season
            break
         end
      end

      if current_season then
         local duration = current_season.end_day - current_season.start_day
         local day_of_season = math.max(1, (day_of_year - season.start_day))
         local completion = math.max(0, math.min(day_of_season / duration, 1))
         if completion then
            return current_season, completion
         else
            return current_season
         end
      end
      assert(false, 'Could not find season for day ' .. tostring(day_of_year))
   end
end

function SeasonsService:_get_calendar_season()
   local current_time_and_date = stonehearth.calendar:get_time_and_date()

   local months = current_time_and_date.month
   local days = current_time_and_date.day + months * CALENDAR_CONSTANTS.days_per_month
   local hours = current_time_and_date.hour + days * CALENDAR_CONSTANTS.hours_per_day
   local minutes = current_time_and_date.minute + hours * CALENDAR_CONSTANTS.minutes_per_hour
   local current_time_in_year = current_time_and_date.second + minutes * CALENDAR_CONSTANTS.seconds_per_minute

   local current_day = current_time_in_year / SECONDS_PER_DAY

   for i = #self._seasons, 1, -1 do
      local season = self._seasons[i]
      if current_day >= season.start_day then
         return season
      end
   end

   assert(false, 'Could not find calendar season for day ' .. tostring(current_day))
end

function SeasonsService:get_seasons_command(session, response)
   if self._seasons then
      self:_resolve_get_seasons_commands({response})
   else
      table.insert(self._get_seasons_futures, response)
   end
end

function SeasonsService:_resolve_get_seasons_commands(responses)
   local result = self:_get_seasons_dict()

   for _, response in ipairs(responses) do
      response:resolve(result)
   end
end

function SeasonsService:_get_seasons_dict()
   local result = {}
   for i, season in ipairs(self._seasons) do
      result[season.id] = season
   end
   return result
end

function SeasonsService:_load_season_config(biome_uri)
   self._seasons = self:_get_seasons_data(biome_uri)

   table.sort(self._seasons, function(a, b)
      return a.start_day < b.start_day
   end)

   for i, season in ipairs(self._seasons) do
      season.end_day = self._seasons[i == #self._seasons and 1 or (i + 1)].start_day
   end

   self._is_in_transition = true -- Force an update, and have "force_update" be true if there is an override
   -- log:debug('ACE Seasons updating transition (transition_tick: nil); Function: _load_season_config(); Season override: %s', self._sv.season_override)
   self:_update_transition()
   radiant.events.listen_once(radiant, 'stonehearth:start_date_set', function(e)
      self._is_in_transition = true -- Force an update.
      self:_update_transition()
      -- log:debug('ACE Seasons updating transition (transition_tick: nil); Function: start_date_set listener; Season override: %s', self._sv.season_override)
      radiant.events.trigger_async(self, 'stonehearth:seasons:initial_set')
   end)

   self:_resolve_get_seasons_commands(self._get_seasons_futures)
   self._get_seasons_futures = {}

   radiant.events.trigger_async(radiant, 'stonehearth:seasons_set')
end

function SeasonsService:_get_seasons_data(biome_uri)
   local biome = radiant.resources.load_json(biome_uri)
   assert(biome, 'biome not found: ' .. biome_uri)
   local generation_data = radiant.resources.load_json(biome.generation_file)
   assert(generation_data and generation_data.palettes, 'biome generation_data not found in ' .. biome_uri)
   local default_palette = generation_data.season and generation_data.palettes[generation_data.season] or generation_data.palettes[next(generation_data.palettes)]

   local seasons = {}

   if biome.seasons then
      for id, season_config in pairs(biome.seasons) do
         assert(season_config.start_day and season_config.start_day >= 0 and season_config.start_day < DAYS_PER_YEAR, 'Must specify season start day between 0 and ' .. tostring(DAYS_PER_YEAR))
         table.insert(seasons, self:_get_season_data(biome_uri, generation_data.palettes[id] or default_palette, season_config, id))
      end
   elseif biome.weather then
      -- Just weather. Group it into a single season.
      table.insert(seasons, self:_get_season_data(biome_uri, default_palette, {
         weather = biome.weather
      }))
   else
      -- Not even weather defined. I guess it's always sunny.
      table.insert(seasons, self:_get_season_data(biome_uri, default_palette, {
         weather = {
            {
               uri = DEFAULT_WEATHER,
               weight = 1
            }
         }
      }))
   end

   for _, season in ipairs(seasons) do
      for block, color in pairs(terrain_blocks.default_colors) do
         if not season.terrain_palette[block] then
            season.terrain_palette[block] = color
         end
      end
   end

   return seasons
end

function SeasonsService:_get_season_data(biome_uri, palette, config, id)
   return {
      id = id or 'default',
      display_name = config.display_name or '',
      description = config.description or '',
      start_day = config.start_day or 0,
      sunlight = config.sunlight or 1,
      humidity = config.humidity or 0,
      biome = biome_uri,
      weather = config.weather,
      terrain_palette = palette,
      foraging_spot_uri = config.foraging_spot_uri
   }
end

function SeasonsService:_update_transition(transition_tick)
   if not self._seasons or #self._seasons == 0 then
      return
   end

   -- Handle overrides with smooth transitions
   local override_transition = self._sv.override_transition
   if override_transition then
      if transition_tick then
         local transition_duration = stonehearth.calendar:parse_duration(constants.seasons.OVERRIDE_TRANSITION_LENGTH)
         local update_interval = stonehearth.calendar:parse_duration(constants.seasons.TRANSITION_UPDATE_INTERVAL)

         override_transition.t = math.min(1, override_transition.t + update_interval / transition_duration)
      end
      local target_season = nil
      for _, season in ipairs(self._seasons) do
         if season.id == override_transition.to then
            target_season = season
            break
         end
      end
      if target_season and (not self._sv.current_season or self._sv.current_season.id ~= target_season.id) then
         self._sv.current_season = target_season
         radiant.events.trigger_async(self, 'stonehearth:seasons:changed')
      end
      self._sv.transition = {
         from = override_transition.from,
         to = override_transition.to,
         t = override_transition.t
      }
      self.__saved_variables:mark_changed()
      radiant.events.trigger_async(self, 'stonehearth:seasons:transition', self._sv.transition)
      -- Transition completed.
      if override_transition.t >= 1 then
         self._sv.override_transition = nil
         self.__saved_variables:mark_changed()
      end
      return
   end

   -- Handle an active override without an ongoing transition.
   if self._sv.season_override then
      local season = nil
      for _, listed_season in ipairs(self._seasons) do
         if listed_season.id == self._sv.season_override.id then
            season = listed_season
            break
         end
      end
      if season then
         local season_changed = not self._sv.current_season or self._sv.current_season.id ~= season.id
         local transition_changed = not self._sv.transition or self._sv.transition.from ~= season.id or self._sv.transition.to ~= season.id or self._sv.transition.t ~= 1
         self._sv.current_season = season

         if season_changed then
            radiant.events.trigger_async(self, 'stonehearth:seasons:changed')
         end

         if transition_changed then
            self._sv.transition = {
               from = season.id,
               to = season.id,
               t = 1
            }
            radiant.events.trigger_async(self, 'stonehearth:seasons:transition', self._sv.transition)
         end

         if season_changed or transition_changed then
            self.__saved_variables:mark_changed()
         end

         return
      end
   end

   -- Original single-season biome handling.
   if #self._seasons == 1 then
      if not self._sv.current_season then
         self._sv.current_season = self._seasons[1]
         self.__saved_variables:mark_changed()
      end

      return
   end

   local current_time_and_date = stonehearth.calendar:get_time_and_date()
   local months = current_time_and_date.month
   local days = current_time_and_date.day + months * CALENDAR_CONSTANTS.days_per_month
   local hours = current_time_and_date.hour + days * CALENDAR_CONSTANTS.hours_per_day
   local minutes = current_time_and_date.minute + hours * CALENDAR_CONSTANTS.minutes_per_hour
   local current_time_in_year = current_time_and_date.second + minutes * CALENDAR_CONSTANTS.seconds_per_minute
   local current_day = current_time_in_year / SECONDS_PER_DAY

   local current_season_index, current_season, previous_season
   for i = #self._seasons, 1, -1 do
      local season = self._seasons[i]
      if current_day >= season.start_day then
         current_season_index = i
         current_season = season
         previous_season = self._seasons[i == 1 and #self._seasons or (i - 1)]
         break
      end
   end
   assert(current_season)
   assert(previous_season)

   -- TODO: This doesn't work if a new season start TRANSITION_LENGTH before year end, but that's probably fine.
   local transition_start_day = current_season.start_day
   local transition_start_time = transition_start_day * SECONDS_PER_DAY

   local t = (current_time_in_year - transition_start_time) / stonehearth.calendar:parse_duration(constants.seasons.TRANSITION_LENGTH)
   -- slight changes needed for season override
   if t > 0 and t < 1 then
      self._is_in_transition = true
   elseif self._is_in_transition then
      -- One final update to switch fully to the new season.
      t = 1
      self._is_in_transition = false
   else
      -- Too early or too late.
      return
   end

   self._sv.transition = {
      from = previous_season.id,
      to = current_season.id,
      t = t
   }

   if not self._sv.current_season or self._sv.current_season.id ~= current_season.id then
      self._sv.current_season = current_season
      radiant.events.trigger_async(self, 'stonehearth:seasons:changed')
   end

   self.__saved_variables:mark_changed()
   radiant.events.trigger_async(self, 'stonehearth:seasons:transition', self._sv.transition)

end

return SeasonsService
