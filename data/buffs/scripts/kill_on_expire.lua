local KillOnExpire = class()

function KillOnExpire:on_buff_removed(entity, buff)
   local tuning = buff:get_json().script_info or nil

   if buff and buff:is_duration_expired() then
      if tuning and tuning.remove_loot then
         entity:remove_component('stonehearth:loot_drops')
      end

      if tuning and tuning.kill_through_health then
         radiant.entities.set_health(entity, 0)
      else
         radiant.entities.kill_entity(entity)
      end
   end
end

return KillOnExpire