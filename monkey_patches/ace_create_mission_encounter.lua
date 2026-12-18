local rng = _radiant.math.get_default_rng()
local Entity = _radiant.om.Entity
local game_master_lib = require 'stonehearth.lib.game_master.game_master_lib'
local CreateMission = require 'stonehearth.services.server.game_master.controllers.encounters.create_mission_encounter'

local AceCreateMission = class()

local MISSION_CONTROLLER = 'stonehearth:game_master:missions:'

--AceCreateMission._ace_old_start = CreateMission.start
function AceCreateMission:start(ctx, info)
   assert(info.spawn_range)
   assert(info.spawn_range.min)
   assert(info.spawn_range.max)

   self._sv.ctx = ctx
   self._sv.info = info

   local location = (info.use_spawners and self:_determine_spawner_location(info.use_spawners)) or
                     (info.use_previous_enemy_location and ctx.enemy_location)
   if location then
      self:_start_mission('set_location', location)
   else
      self:_create_searcher()
   end
end

AceCreateMission._ace_old_stop = CreateMission.stop
function AceCreateMission:stop()
   self:_destroy_alert_bulletin()
   self:_ace_old_stop()
end

function AceCreateMission:_determine_spawner_location(spawners)
   local results = {}
   for _, entity in ipairs(spawners) do
      local spawner = self._sv.ctx:get(entity)
      if radiant.util.is_a(spawner, Entity) and spawner:is_valid() then
         table.insert(results, spawner)
      end
   end

   if #results > 0 then
      local selected_spawner = results[rng:get_int(1, #results)]

      local location = radiant.entities.get_world_grid_location(selected_spawner)
      return radiant.terrain.find_placement_point(location, 2, 5) or location
   end
end

function AceCreateMission:_start_mission(op, location)
   self:_destroy_alert_bulletin()
   local info = self._sv.info
   if op == 'abort' then
      local on_searcher_failure = info.on_searcher_failure

      -- ACE: create a notification if searcher fails
      if on_searcher_failure and on_searcher_failure.notification then        
         local alert = stonehearth.bulletin_board:post_bulletin(self._sv.ctx.player_id)
            :set_ui_view('StonehearthGenericBulletinDialog')
            :set_callback_instance(self)
            :set_data({
               title = on_searcher_failure.notification.title,
               message = on_searcher_failure.notification.message,
               ok_callback = '_on_bulletin_ok',
            })
         self._sv.search_alert_id = alert:get_id()
      end

      -- Retry after some delay if specified in json
      if on_searcher_failure and on_searcher_failure.retry then
         self._sv.timer = stonehearth.calendar:set_persistent_timer("Retry AceCreateMission",
                                                                     stonehearth.constants.encounters.DEFAULT_SEARCHER_DELAY,
                                                                     radiant.bind(self, '_create_searcher'))
      -- Destroy the tree starting at specified root
      elseif on_searcher_failure and on_searcher_failure.destroy_tree then
         local root_node = on_searcher_failure.destroy_tree.root
         if root_node then
            game_master_lib.destroy_tree(root_node, on_searcher_failure.destroy_tree.destroy_root, self._sv.ctx)
         end
      else
      -- Destroy this node if no location was found and searcher failure options were not specified
         self:_destroy_node()
      end
   else
      local ctx = self._sv.ctx

      assert(info.mission)
      assert(info.mission.role)

      ctx.enemy_location = location

      local mission_controller_name = MISSION_CONTROLLER .. info.mission.role
      local mission = radiant.create_controller(mission_controller_name, info)
      assert(mission)

      self._sv.mission = mission
      mission:start(ctx, info.mission)

      -- all done!  trigger the next guy
      ctx.arc:trigger_next_encounter(ctx)
   end
end

function AceCreateMission:_on_bulletin_ok()
   self:_destroy_alert_bulletin()
end

function AceCreateMission:_destroy_alert_bulletin()
   if self._sv.search_alert_id then
      stonehearth.bulletin_board:remove_bulletin(self._sv.search_alert_id)
      self._sv.search_alert_id = nil
   end
end

return AceCreateMission