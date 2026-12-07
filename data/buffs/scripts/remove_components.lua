local RemoveComponents = class()

function RemoveComponents:on_buff_added(entity, buff)
   self._tuning = buff:get_json().script_info

   for _, component in ipairs(self._tuning.components_to_remove) do
      entity:remove_component(component)
   end
end

return RemoveComponents
