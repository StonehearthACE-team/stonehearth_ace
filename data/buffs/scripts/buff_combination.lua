-- checks for a list of buffs when added and if one of them is present, remove it and itself and add a third buff.
local BuffCombination = class()

function BuffCombination:on_buff_added(entity, buff)
   self._tuning = buff:get_json().script_info
   self._entity = entity

   self:_check_combination(buff)

   if self._tuning.listen_for_buffs then
      self._buff_listener = radiant.events.listen(self._entity, 'stonehearth:buff_added', function()
         self:_check_combination(buff)
      end)
   end
end

function BuffCombination:_check_combination(buff)
   if not self._tuning then
      return
   end

   for _, condition_buff in ipairs(self._tuning.check_for) do
      if radiant.entities.has_buff(self._entity, condition_buff) then
         self:_combine(buff)
         break
      end
   end
end

function BuffCombination:_combine(buff)
   for _, condition_buff in ipairs(self._tuning.check_for) do
      radiant.entities.remove_buff(self._entity, condition_buff)
   end

   for _, combined_buff in ipairs(self._tuning.combines_into) do
      radiant.entities.add_buff(self._entity, combined_buff, {
         source = buff:get_source(),
         source_player = buff:get_source_player()
      })
   end

   buff:destroy()
end

function BuffCombination:on_buff_removed(entity, buff)
   if self._buff_listener then
      self._buff_listener:destroy()
      self._buff_listener = nil
   end
end

return BuffCombination
