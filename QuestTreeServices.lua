local _, addon = ...
addon = addon or {}

addon.State = addon.State or {}
addon.Config = addon.Config or {
    maxLogEntries = 100,
    maxErrorEntries = 40,
    nodeWidth = 190,
    nodeHeight = 78,
    horizontalSpacing = 45,
    verticalSpacing = 36,
    margin = 30,
    colors = {
        completed = { 0.25, 0.65, 0.35 },
        active = { 1, 0.45, 0.05 },
        available = { 1, 0.9, 0.1 },
        underlevel = { 1, 0.65, 0.1 },
        restricted = { 0.62, 0.52, 0.72 },
        locked = { 0.5, 0.5, 0.5 },
        unknown = { 0.7, 0.7, 0.7 },
    },
    labels = {
        completed = "Completed",
        active = "Active",
        available = "Available",
        underlevel = "UNDER LEVEL",
        restricted = "Restricted",
        locked = "Locked",
        unknown = "Unknown",
    },
}
addon.Config.colors = addon.Config.colors or {}
addon.Config.labels = addon.Config.labels or {}
addon.Config.colors.restricted = addon.Config.colors.restricted or { 0.62, 0.52, 0.72 }
addon.Config.labels.restricted = addon.Config.labels.restricted or "Restricted"

function addon.Log(message)
    if type(QuestTreeLog) ~= "table" then
        QuestTreeLog = {}
    end
    if #QuestTreeLog >= addon.Config.maxLogEntries then
        table.remove(QuestTreeLog, 1)
    end
    table.insert(QuestTreeLog, date("%H:%M:%S") .. " " .. message)
end

function addon.Notify(message)
    print("|cff33ff99QuestTree:|r " .. message)
end

function addon.RecordError(scope, err)
    if type(QuestTreeDebugSnapshot) ~= "table" then
        QuestTreeDebugSnapshot = {}
    end
    if type(QuestTreeDebugSnapshot.errors) ~= "table" then
        QuestTreeDebugSnapshot.errors = {}
    end
    local entry = date("%Y-%m-%d %H:%M:%S") .. " [" .. scope .. "] " .. tostring(err)
    local errors = QuestTreeDebugSnapshot.errors
    if #errors >= addon.Config.maxErrorEntries then
        table.remove(errors, 1)
    end
    table.insert(errors, entry)
    QuestTreeDebugSnapshot.lastError = tostring(err)
    QuestTreeDebugSnapshot.lastScope = scope
    QuestTreeDebugSnapshot.lastTime = date("%Y-%m-%d %H:%M:%S")
    if type(debugstack) == "function" then
        QuestTreeDebugSnapshot.lastStack = debugstack(3, 10, 10)
    else
        QuestTreeDebugSnapshot.lastStack = nil
    end
end

function addon.CountEntries(values)
    local count = 0
    if type(values) == "table" then
        for _ in ipairs(values) do
            count = count + 1
        end
    end
    return count
end

function addon.FormatQuestInfo(quest, id)
    if not quest then
        return "ID " .. id .. "  Lv ?  Data unavailable"
    end
    local requiredLevel = quest.requiredLevel or quest.minLevel or "?"
    local preAnyCount = addon.CountEntries(quest.preQuestSingle)
    local preAllCount = addon.CountEntries(quest.preQuestGroup)
    local requirementSummary
    if preAnyCount > 0 then
        requirementSummary = "Req any: " .. preAnyCount
    elseif preAllCount > 0 then
        requirementSummary = "Req all: " .. preAllCount
    else
        requirementSummary = "Req: none"
    end
    return "ID " .. id .. "  Lv " .. requiredLevel .. "  " .. requirementSummary
end

function addon.GetQuestieModules()
    local state = addon.State
    if state.questieDB and state.zoneDB and state.questiePlayer then
        return state.questieDB, state.zoneDB, state.questiePlayer
    end
    if not QuestieLoader or type(QuestieLoader.ImportModule) ~= "function" then
        error("QuestieLoader is unavailable. Check that a compatible Questie is enabled.")
    end

    local db = QuestieLoader:ImportModule("QuestieDB")
    local zones = QuestieLoader:ImportModule("ZoneDB")
    local player = QuestieLoader:ImportModule("QuestiePlayer")
    if type(db.GetQuest) ~= "function"
        or type(db.IsPreQuestSingleFulfilled) ~= "function"
        or type(db.IsPreQuestGroupFulfilled) ~= "function"
        or type(db.QueryQuestSingle) ~= "function"
        or type(zones.GetZonesWithQuests) ~= "function"
        or type(player.GetCurrentZoneId) ~= "function" then
        error("Questie modules are unavailable or incompatible.")
    end

    state.questieDB = db
    state.zoneDB = zones
    state.questiePlayer = player
    return db, zones, player
end

function addon.GetCurrentZoneId(modulesZoneDB, modulesQuestiePlayer)
    local zoneID = modulesQuestiePlayer:GetCurrentZoneId()
    if zoneID then
        return zoneID
    end
    if type(GetRealZoneText) == "function" then
        local zoneName = GetRealZoneText()
        if zoneName and zoneName ~= "" and type(modulesZoneDB.GetAreaIdByName) == "function" then
            return modulesZoneDB:GetAreaIdByName(zoneName)
        end
    end
    return nil
end

local function normalizeEligibilityReason(value)
    if type(value) ~= "string" then
        return nil
    end
    local lowered = string.lower(value)
    if string.find(lowered, "race", 1, true) then
        return "race"
    end
    if string.find(lowered, "class", 1, true) then
        return "class"
    end
    return nil
end

local function formatEligibilityResult(doable, a, b, c)
    local result = {
        doable = doable and true or false,
        reason = nil,
        detail = nil,
    }
    if result.doable then
        return result
    end

    if type(a) == "table" then
        result.reason = normalizeEligibilityReason(a.reason) or normalizeEligibilityReason(a.type) or normalizeEligibilityReason(a.category)
        result.detail = a.detail or a.message or a.text
    else
        result.reason = normalizeEligibilityReason(a)
    end

    if not result.reason then
        result.reason = normalizeEligibilityReason(b) or normalizeEligibilityReason(c)
    end
    if not result.detail then
        if type(b) == "string" and normalizeEligibilityReason(b) == nil then
            result.detail = b
        elseif type(c) == "string" and normalizeEligibilityReason(c) == nil then
            result.detail = c
        elseif type(a) == "string" and normalizeEligibilityReason(a) == nil then
            result.detail = a
        end
    end
    return result
end

local function getQuestiePlayerIdentity(modulesQuestiePlayer)
    local raceValue
    local classValue
    if type(modulesQuestiePlayer) == "table" then
        if type(modulesQuestiePlayer.GetRace) == "function" then
            local ok, value = pcall(modulesQuestiePlayer.GetRace, modulesQuestiePlayer)
            if ok then raceValue = value end
        end
        if type(modulesQuestiePlayer.GetClass) == "function" then
            local ok, value = pcall(modulesQuestiePlayer.GetClass, modulesQuestiePlayer)
            if ok then classValue = value end
        end
        if raceValue == nil then
            raceValue = modulesQuestiePlayer.race or modulesQuestiePlayer.playerRace
        end
        if classValue == nil then
            classValue = modulesQuestiePlayer.class or modulesQuestiePlayer.playerClass
        end
    end
    return raceValue, classValue
end

function addon.EnsureQuestEligibilitySupport(db, modulesQuestiePlayer)
    local state = addon.State
    if state.eligibilitySupported ~= nil then
        return state.eligibilitySupported and true or false
    end
    local supported = false
    if type(Questie) == "table"
        and type(Questie.Quest) == "table"
        and type(Questie.Quest.IsDoable) == "function" then
        supported = true
    elseif type(db) == "table" and type(db.IsDoable) == "function" then
        supported = true
    end
    state.eligibilitySupported = supported and true or false
    if not state.eligibilitySupported and not state.eligibilitySupportLogged then
        addon.Log("Race/class eligibility unavailable in this Questie build; restricted filter disabled.")
        state.eligibilitySupportLogged = true
    end
    if modulesQuestiePlayer and supported then
        local raceValue, classValue = getQuestiePlayerIdentity(modulesQuestiePlayer)
        state.eligibilityPlayerRace = raceValue
        state.eligibilityPlayerClass = classValue
    end
    return state.eligibilitySupported
end

function addon.GetQuestEligibility(db, questID, modulesQuestiePlayer)
    local state = addon.State
    if not addon.EnsureQuestEligibilitySupport(db, modulesQuestiePlayer) then
        return { doable = true, reason = nil, detail = nil }
    end

    local playerRace = state.eligibilityPlayerRace
    local playerClass = state.eligibilityPlayerClass
    if (playerRace == nil or playerClass == nil) and modulesQuestiePlayer then
        playerRace, playerClass = getQuestiePlayerIdentity(modulesQuestiePlayer)
        state.eligibilityPlayerRace = playerRace
        state.eligibilityPlayerClass = playerClass
    end

    if type(Questie) == "table"
        and type(Questie.Quest) == "table"
        and type(Questie.Quest.IsDoable) == "function" then
        local ok, doable, a, b, c = pcall(Questie.Quest.IsDoable, questID)
        if ok and type(doable) == "boolean" then
            return formatEligibilityResult(doable, a, b, c)
        end
    end

    if type(db) == "table" and type(db.IsDoable) == "function" then
        local ok, doable, a, b, c = pcall(db.IsDoable, db, questID, playerRace, playerClass)
        if ok and type(doable) == "boolean" then
            return formatEligibilityResult(doable, a, b, c)
        end
        ok, doable, a, b, c = pcall(db.IsDoable, db, questID)
        if ok and type(doable) == "boolean" then
            return formatEligibilityResult(doable, a, b, c)
        end
    end

    return { doable = true, reason = nil, detail = nil }
end

function addon.GetQuestState(db, questID, completedSet)
    local quest = db.GetQuest(questID)
    if not quest then
        return nil, "unknown", "Quest is not in this client's Questie database."
    end
    if not C_QuestLog or not C_QuestLog.IsQuestFlaggedCompleted or not C_QuestLog.IsOnQuest then
        return quest, "unknown", "Quest status API is unavailable."
    end
    local isCompleted
    if type(completedSet) == "table" and completedSet[questID] ~= nil then
        isCompleted = completedSet[questID] and true or false
    else
        isCompleted = C_QuestLog.IsQuestFlaggedCompleted(questID) and true or false
    end
    if isCompleted then
        return quest, "completed"
    end
    if C_QuestLog.IsOnQuest(questID) then
        return quest, "active"
    end

    if not Questie or not Questie.db or not Questie.db.char or not Questie.db.char.complete then
        return quest, "unknown", "Questie completion data is not ready."
    end
    local prerequisitesMet
    if quest.preQuestSingle and next(quest.preQuestSingle) then
        prerequisitesMet = db:IsPreQuestSingleFulfilled(quest.preQuestSingle)
    else
        prerequisitesMet = db:IsPreQuestGroupFulfilled(quest.preQuestGroup)
    end
    if not prerequisitesMet then
        return quest, "locked"
    end
    local eligibility = addon.GetQuestEligibility(db, questID, addon.State and addon.State.questiePlayer or nil)
    if eligibility and eligibility.doable == false then
        local detail = eligibility.detail
        if type(detail) == "string" and detail ~= "" then
            if eligibility.reason == "race" then
                return quest, "restricted", "Race: " .. detail, eligibility
            elseif eligibility.reason == "class" then
                return quest, "restricted", "Class: " .. detail, eligibility
            end
            return quest, "restricted", detail, eligibility
        end
        return quest, "restricted", "race/class requirement not met", eligibility
    end
    local requiredLevel = quest.requiredLevel or quest.minLevel
    if type(requiredLevel) ~= "number" then
        return quest, "unknown", "Quest minimum level is unavailable."
    end
    local playerLevel = UnitLevel("player")
    if not playerLevel or playerLevel <= 0 then
        return quest, "unknown", "Player level is unavailable."
    end
    if playerLevel < requiredLevel then
        return quest, "underlevel"
    end
    return quest, "available"
end

local function isQuestCompleted(questID)
    if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted and C_QuestLog.IsQuestFlaggedCompleted(questID) then
        return true
    end
    if Questie and Questie.db and Questie.db.char and Questie.db.char.complete and Questie.db.char.complete[questID] then
        return true
    end
    return false
end

function addon.GetQuestBlockerSummary(db, questID, quest, state, reason)
    if state == "active" then
        return "in log"
    end
    if state == "completed" then
        return "done"
    end
    if state == "available" then
        return "ready"
    end
    if state == "underlevel" then
        local requiredLevel = quest and (quest.requiredLevel or quest.minLevel)
        local playerLevel = UnitLevel("player")
        if type(requiredLevel) == "number" and type(playerLevel) == "number" and playerLevel > 0 and requiredLevel > playerLevel then
            return "+" .. (requiredLevel - playerLevel) .. " levels"
        end
        return "level too low"
    end
    if state == "restricted" then
        local eligibility = addon.GetQuestEligibility(db, questID, addon.State and addon.State.questiePlayer or nil)
        if eligibility.reason == "race" then
            if eligibility.detail and eligibility.detail ~= "" then
                return "Race: " .. eligibility.detail
            end
            return "Race requirement not met"
        elseif eligibility.reason == "class" then
            if eligibility.detail and eligibility.detail ~= "" then
                return "Class: " .. eligibility.detail
            end
            return "Class requirement not met"
        end
        if reason and reason ~= "" then
            return reason
        end
        if eligibility.detail and eligibility.detail ~= "" then
            return eligibility.detail
        end
        return "race/class requirement not met"
    end
    if state == "locked" and quest then
        local preSingle = quest.preQuestSingle
        if type(preSingle) == "table" and next(preSingle) then
            return "need 1 of " .. tostring(#preSingle) .. " prereqs"
        end
        local preGroup = quest.preQuestGroup
        if type(preGroup) == "table" and next(preGroup) then
            local missing = 0
            for _, preQuestID in ipairs(preGroup) do
                if not isQuestCompleted(math.abs(preQuestID)) then
                    missing = missing + 1
                end
            end
            return "need " .. tostring(missing) .. " prereqs"
        end
        return "prereqs unmet"
    end
    if state == "unknown" then
        if reason and reason ~= "" then
            return reason
        end
        return "data unavailable"
    end
    return nil
end

function addon.FocusQuestInQuestie(questID, quest)
    if type(questID) ~= "number" or questID <= 0 then
        return false, "Invalid quest ID."
    end
    if not QuestieLoader or type(QuestieLoader.ImportModule) ~= "function" then
        return false, "Questie loader is unavailable."
    end

    local trackerUtils = QuestieLoader:ImportModule("TrackerUtils")
    if type(trackerUtils) ~= "table" or type(trackerUtils.FocusQuest) ~= "function" then
        return false, "Questie focus API is unavailable in this build."
    end

    local focused = trackerUtils:FocusQuest(questID, quest and quest.enrichment or nil)
    if not focused then
        return false, "Questie cannot focus this quest right now."
    end

    local questieTracker = QuestieLoader:ImportModule("QuestieTracker")
    local combatQueue = QuestieLoader:ImportModule("QuestieCombatQueue")
    if type(combatQueue) == "table" and type(combatQueue.Queue) == "function"
        and type(questieTracker) == "table" and type(questieTracker.Update) == "function" then
        combatQueue:Queue(function()
            questieTracker:Update()
        end)
    elseif type(questieTracker) == "table" and type(questieTracker.Update) == "function" then
        questieTracker:Update()
    end

    return true
end

function addon.ShowQuestOnMapInQuestie(questID, quest)
    if type(questID) ~= "number" or questID <= 0 then
        return false, "Invalid quest ID."
    end
    if not QuestieLoader or type(QuestieLoader.ImportModule) ~= "function" then
        return false, "Questie loader is unavailable."
    end

    local trackerUtils = QuestieLoader:ImportModule("TrackerUtils")
    if type(trackerUtils) ~= "table" or type(trackerUtils.ShowQuestOnMap) ~= "function" then
        return false, "Questie map-focus API is unavailable in this build."
    end

    local shown = trackerUtils.ShowQuestOnMap(questID, quest and quest.enrichment or nil)
    if not shown then
        return false, "Questie cannot show this quest on the map right now."
    end
    return true
end
