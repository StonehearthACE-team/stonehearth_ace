local BluebellScript = class()

function BluebellScript:on_buff_added(entity, buff)
   if entity and entity:is_valid() then
      self._buff_json = buff._json
	   self._tuning = buff:get_json().script_info
      
      local rrn = entity:get_component('stonehearth:renewable_resource_node')
      if rrn then
         if self._tuning.default_model_variant then
            local render_info = entity:add_component('render_info')
            rrn:set_custom_model_variant('default', self._tuning.default_model_variant)
            render_info:set_model_variant(self._tuning.default_model_variant)
         end
         if self._tuning.half_renewed_model_variant then
            rrn:set_custom_model_variant('half_renewed', self._tuning.half_renewed_model_variant)
         end
         if self._tuning.depleted_model_variant then
            rrn:set_custom_model_variant('depleted', self._tuning.depleted_model_variant)
         end
      end
   end
end

function BluebellScript:on_buff_removed()
end

return BluebellScript