local JoinCombat = radiant.class()
JoinCombat.name = 'join combat'
JoinCombat.does = 'stonehearth:combat'
JoinCombat.args = {}
JoinCombat.priority = 0.03

function JoinCombat:start_thinking(ai, entity, args)
   self._ai = ai
   self._entity = entity
   self._args = args
   self._ready = false

   self:_update_think_output(ai, entity, args)

   if self._ready then
      return
   end

   self:_create_target_acquired_trace()
   self:_create_party_changed_trace()
end

function JoinCombat:_update_think_output(ai, entity, args)
   local party_component = radiant.entities.get_party_component(entity)
   if not party_component then
      return
   end

   local target = stonehearth.combat:get_primary_target(entity)
   if target then
      -- already in combat, nothing to do
      -- no need to clear think output
      return
   end

   local stance = stonehearth.combat:get_stance(entity)
   if stance ~= 'aggressive' then
      return
   end

   local closest_distance_sq = nil
   local closest_member = nil
   local location = radiant.entities.get_world_location(entity)

   for id, member in party_component:each_member() do
      -- ACE: Make sure the party member exists in the world to prevent dispatched/suspended soldiers from causing issues
      if member ~= entity and radiant.entities.exists_in_world(member) then
         local target = stonehearth.combat:get_primary_target(member)
         local targeting_an_enemy = target ~= nil
                                and target:get_player_id() ~= member:get_player_id()
                                -- to avoid combat units chasing hunters into "combat" with animals
                                and radiant.entities.get_attribute(target, 'menace', 1) >= stonehearth.constants.combat.MIN_MENACE_FOR_COMBAT
         if targeting_an_enemy then
            local member_location = radiant.entities.get_world_location(member)
            -- ACE: Just some extra safeties/nil checks
            local distance_sq = member_location and location:distance_to_squared(member_location)
            if distance_sq and (not closest_distance_sq or distance_sq < closest_distance_sq) then
               closest_distance_sq = distance_sq
               closest_member = member
            end
         end
      end
   end

   -- don't chase if we're already close to our ally, looks silly and can ai spin when
   -- chase entity executes trivially
   if closest_member and closest_distance_sq > 4 then
      self._ready = true
      ai:set_think_output({ entity = closest_member })
      self:_cleanup()
   end
end

function JoinCombat:_create_party_changed_trace()
   self._party_changed_trace = radiant.events.listen(self._entity, 'stonehearth:party:party_changed', function()
            self:_create_target_acquired_trace()
            self:_update_think_output(self._ai, self._entity, self._args)
         end)
end

function JoinCombat:_destroy_party_changed_trace()
   if self._party_changed_trace then
      self._party_changed_trace:destroy()
      self._party_changed_trace = nil
   end
end

function JoinCombat:_create_target_acquired_trace()
   self:_destroy_target_acquired_trace()

   local party = radiant.entities.get_party(self._entity)
   if not party then
      return
   end

   self._target_acquired_trace = radiant.events.listen(party, 'stonehearth:combat:target_acquired', function()
         self:_update_think_output(self._ai, self._entity, self._args)
      end)
end

function JoinCombat:_destroy_target_acquired_trace()
   if self._target_acquired_trace then
      self._target_acquired_trace:destroy()
      self._target_acquired_trace = nil
   end
end

function JoinCombat:_cleanup()
   self:_destroy_target_acquired_trace()
   self:_destroy_party_changed_trace()
end

function JoinCombat:stop_thinking(ai, entity, args)
   self:_cleanup()
end

local ai = stonehearth.ai
return ai:create_compound_action(JoinCombat)
         :execute('stonehearth:chase_entity', {
            target = ai.PREV.entity,
         })
