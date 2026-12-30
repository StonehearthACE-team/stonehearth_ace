
local CampaignCategoryManager = class()

-- ACE: Adding nil checks here because apparently the campaign can be destroyed before it reaches this point?
function CampaignCategoryManager:remove_campaign(subtype, clear_completion_data)
   if self._sv.running_campaigns and self._sv.running_campaigns[subtype] then
      self._sv.running_campaigns[subtype] = nil
   end

   if clear_completion_data and self._sv.campaign_completion and self._sv.campaign_completion[subtype] then
      self._sv.campaign_completion[subtype] = nil
   end

   if self._sv.campaigns and self._sv.campaigns[subtype] then
      self._sv.campaigns[subtype] = nil
   end
   
   self.__saved_variables:mark_changed()
end

return CampaignCategoryManager
