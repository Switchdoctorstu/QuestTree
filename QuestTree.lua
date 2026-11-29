local addonName, addon = ...
addon = addon or {}

SLASH_QUESTTREE1 = "/qt"
SlashCmdList["QUESTTREE"] = function(message)
    if type(addon.HandleSlash) == "function" then
        addon.HandleSlash(message)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, _, loadedAddon)
    if loadedAddon ~= addonName then return end
    self:UnregisterEvent("ADDON_LOADED")
    if type(QuestTreeLog) ~= "table" then
        QuestTreeLog = {}
    end
    if type(QuestTreeDebugSnapshot) ~= "table" then
        QuestTreeDebugSnapshot = {}
    end
    addon.Log("Addon loaded; starting panel initialization.")
    local ok, err = xpcall(addon.CreatePanel, function(message) return tostring(message) end)
    if not ok then
        addon.Log("Panel initialization failed: " .. err)
        addon.RecordError("panel-init", err)
        addon.Notify("Panel initialization failed. Type /qt log for details.")
        geterrorhandler()(err)
    end
end)
