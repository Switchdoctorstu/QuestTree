local _, addon = ...
addon = addon or {}

local function createSlider(parent, orientation)
    local slider = CreateFrame("Slider", nil, parent)
    slider:SetOrientation(orientation)
    slider:SetMinMaxValues(0, 0)
    slider:SetValueStep(1)
    if slider.SetObeyStepOnDrag then
        slider:SetObeyStepOnDrag(true)
    end
    slider:SetThumbTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    local background = slider:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.15, 0.15, 0.15, 0.8)
    return slider
end

local function createBorder(button)
    local border = {}
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local texture = button:CreateTexture(nil, "OVERLAY")
        if side == "TOP" or side == "BOTTOM" then
            texture:SetHeight(2)
            texture:SetPoint(side .. "LEFT")
            texture:SetPoint(side .. "RIGHT")
        else
            texture:SetWidth(2)
            texture:SetPoint("TOP" .. side)
            texture:SetPoint("BOTTOM" .. side)
        end
        border[#border + 1] = texture
    end
    return border
end

local function createDashedBorder(button, dashes, nodeWidth, nodeHeight)
    dashes = dashes or {}
    nodeWidth = nodeWidth or addon.Config.nodeWidth
    nodeHeight = nodeHeight or addon.Config.nodeHeight
    local index = 1
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local horizontal = side == "TOP" or side == "BOTTOM"
        local length = horizontal and nodeWidth or nodeHeight
        for offset = 0, length - 1, 12 do
            local dash = dashes[index]
            if not dash then
                dash = button:CreateTexture(nil, "OVERLAY")
                dashes[index] = dash
            end
            dash:ClearAllPoints()
            if horizontal then
                dash:SetSize(math.min(7, length - offset), 2)
                dash:SetPoint(side .. "LEFT", button, side .. "LEFT", offset, 0)
            else
                dash:SetSize(2, math.min(7, length - offset))
                dash:SetPoint("TOP" .. side, button, "TOP" .. side, 0, -offset)
            end
            dash:SetColorTexture(1, 0.65, 0.1, 1)
            dash:Show()
            index = index + 1
        end
    end
    for hiddenIndex = index, #dashes do
        dashes[hiddenIndex]:Hide()
    end
    return dashes
end

local function setVisible(textures, shown)
    for _, texture in ipairs(textures) do
        if shown then texture:Show() else texture:Hide() end
    end
end

function addon.CreatePanel()
    local panel = CreateFrame("Frame", "QuestTreeFrame", UIParent, "BasicFrameTemplateWithInset")
    panel:SetSize(760, 540)
    panel:SetPoint("CENTER")
    panel:SetMovable(true)
    panel:SetResizable(true)
    if panel.SetResizeBounds then
        panel:SetResizeBounds(420, 300)
    elseif panel.SetMinResize then
        panel:SetMinResize(420, 300)
    end
    panel:EnableMouse(true)
    panel:RegisterForDrag("LeftButton")
    panel:SetScript("OnDragStart", panel.StartMoving)
    panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
    panel:SetScript("OnHide", panel.StopMovingOrSizing)
    panel.TitleText:SetText("Quest Tree")
    panel:Hide()

    local db, zones, player = addon.GetQuestieModules()
    local zoneQuestMap = {}
    local zoneNames = {}
    local sortedZoneIDs = {}
    local selectedZoneID
    local userSelectedZone = false
    local showLockedQuests = true
    local showUnderLevelQuests = true
    local showRestrictedQuests = false
    local zoneDropdown
    local zoneSelectorLabel
    local zoneFilterBox
    local lockedFilter
    local underLevelFilter
    local restrictedFilter
    local searchBox
    local jumpButton
    local controlsCollapsed = false
    local nodes, connections = {}, {}
    local nodePoolByQuestID = {}
    local linePoolByEdgeKey = {}
    local nodePoolLastUsed = {}
    local linePoolLastUsed = {}
    local poolGeneration = 0
    local maxNodePoolSize = 600
    local maxLinePoolSize = 2400
    local graphCacheByVersion = {}
    local extractionCache = {}
    local layoutCache = {}
    local zoneCatalogGeneration = 0
    local stateGeneration = 0
    local lastZoneLayoutContext
    local animatedNodes = {}
    local stateRefreshPending = false
    local reportedReasons = {}
    local lastError
    local canvasWidth, canvasHeight = 1, 1
    local lineSupportLogged = false
    local activeRecommendations = {}
    local recommendationCursor = 0
    local recommendationRankByQuestID = {}
    local lastRecommendationTriggerID
    local lastRecommendationTriggerAt = 0
    local selectedQuestID
    local miniPanel
    local miniZoneStatus
    local miniNextStatus
    local miniPulse
    local miniPulseAnimated = false
    local headingTextFull = ""
    local questCountTextFull = ""
    local chainProgressTextFull = ""
    local recommendationsTextFull = ""
    local filteredZoneIDs = {}
    local zoneContinentByID = {}
    local continentZonesByKey = {}
    local sortedContinentKeys = {}

    local function loadMiniPanelPosition()
        if type(QuestTreeDebugSnapshot) ~= "table" then
            return nil
        end
        local position = QuestTreeDebugSnapshot.miniPanelPosition
        if type(position) ~= "table" then
            return nil
        end
        if type(position.point) ~= "string"
            or type(position.relativePoint) ~= "string"
            or type(position.x) ~= "number"
            or type(position.y) ~= "number" then
            return nil
        end
        return position.point, position.relativePoint, position.x, position.y
    end
    local legendTextFull = "Legend: |cff40a659Done|r  |cffff7300Active|r  |cffffe61aAvailable|r  |cffffa51aUnder level|r  |cff9e85b8Restricted|r  |cff808080Locked|r  |cffffe633#1-#3 Next|r"

    local controlsPanel = CreateFrame("Frame", nil, panel)
    controlsPanel:SetPoint("TOPLEFT", 12, -30)
    controlsPanel:SetPoint("TOPRIGHT", -12, -30)
    controlsPanel:SetHeight(132)
    local controlsBackground = controlsPanel:CreateTexture(nil, "BACKGROUND")
    controlsBackground:SetAllPoints()
    controlsBackground:SetColorTexture(0.05, 0.05, 0.05, 0.55)
    local controlsDivider = controlsPanel:CreateTexture(nil, "BORDER")
    controlsDivider:SetPoint("BOTTOMLEFT", controlsPanel, "BOTTOMLEFT", 0, 0)
    controlsDivider:SetPoint("BOTTOMRIGHT", controlsPanel, "BOTTOMRIGHT", 0, 0)
    controlsDivider:SetHeight(1)
    controlsDivider:SetColorTexture(0.3, 0.3, 0.3, 0.8)

    local heading = controlsPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    heading:SetPoint("BOTTOMLEFT", controlsPanel, "BOTTOMLEFT", 280, 8)
    heading:SetPoint("BOTTOMRIGHT", controlsPanel, "BOTTOMRIGHT", -170, 8)
    heading:SetJustifyH("LEFT")
    local chainProgressStatus = controlsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    chainProgressStatus:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", 280, -8)
    chainProgressStatus:SetPoint("TOPRIGHT", controlsPanel, "TOPRIGHT", -170, -8)
    chainProgressStatus:SetJustifyH("LEFT")
    chainProgressStatus:SetText("")
    local recommendationsStatus = controlsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    recommendationsStatus:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", 280, -24)
    recommendationsStatus:SetPoint("TOPRIGHT", controlsPanel, "TOPRIGHT", -170, -24)
    recommendationsStatus:SetJustifyH("LEFT")
    recommendationsStatus:SetText("")
    local questCountStatus = controlsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    questCountStatus:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", 280, -40)
    questCountStatus:SetPoint("TOPRIGHT", controlsPanel, "TOPRIGHT", -170, -40)
    questCountStatus:SetJustifyH("RIGHT")
    questCountStatus:SetText("")
    local legendStatus = controlsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    legendStatus:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", 280, -56)
    legendStatus:SetPoint("TOPRIGHT", controlsPanel, "TOPRIGHT", -170, -56)
    legendStatus:SetJustifyH("LEFT")
    legendStatus:SetText("")

    local function utf8Sub(text, charCount)
        if type(utf8) ~= "table" or type(utf8.offset) ~= "function" then
            return string.sub(text, 1, charCount)
        end
        if charCount <= 0 then
            return ""
        end
        local endOffset = utf8.offset(text, charCount + 1)
        if endOffset then
            return string.sub(text, 1, endOffset - 1)
        end
        return text
    end

    local function utf8Length(text)
        if type(utf8) ~= "table" or type(utf8.len) ~= "function" then
            return string.len(text)
        end
        local length = utf8.len(text)
        if not length then
            return string.len(text)
        end
        return length
    end

    local function applyEllipsis(fontString, fullText)
        local text = tostring(fullText or "")
        fontString:SetText(text)
        local availableWidth = fontString:GetWidth() or 0
        if availableWidth <= 0 or text == "" or (fontString.GetStringWidth and fontString:GetStringWidth() <= availableWidth) then
            return
        end

        local ellipsis = "..."
        local low, high = 0, utf8Length(text)
        while low < high do
            local mid = math.floor((low + high + 1) / 2)
            fontString:SetText(utf8Sub(text, mid) .. ellipsis)
            if fontString:GetStringWidth() <= availableWidth then
                low = mid
            else
                high = mid - 1
            end
        end
        if low <= 0 then
            fontString:SetText(ellipsis)
        else
            fontString:SetText(utf8Sub(text, low) .. ellipsis)
        end
    end

    local function applyHeaderTexts()
        applyEllipsis(heading, headingTextFull)
        applyEllipsis(chainProgressStatus, chainProgressTextFull)
        applyEllipsis(recommendationsStatus, recommendationsTextFull)
        applyEllipsis(questCountStatus, questCountTextFull)
        applyEllipsis(legendStatus, legendTextFull)
    end

    local function updateMiniPanelContent()
        if not miniPanel or not miniZoneStatus or not miniNextStatus or not miniPulse then
            return
        end
        local zoneText = "Zone: " .. (selectedZoneID and (zoneNames[selectedZoneID] or ("Zone " .. selectedZoneID)) or "Unknown")
        miniZoneStatus:SetText(zoneText)
        local topRecommendation = activeRecommendations and activeRecommendations[1]
        if topRecommendation then
            local stepText = (topRecommendation.step and topRecommendation.totalSteps)
                and (" " .. topRecommendation.step .. "/" .. topRecommendation.totalSteps) or ""
            miniNextStatus:SetText("Next: " .. topRecommendation.name .. stepText)
            local stateColor = addon.Config.colors[topRecommendation.state] or addon.Config.colors.unknown
            miniNextStatus:SetTextColor(stateColor[1], stateColor[2], stateColor[3], 1)
            miniPulse:SetColorTexture(stateColor[1], stateColor[2], stateColor[3], 1)
            miniPulseAnimated = topRecommendation.state == "active" or topRecommendation.state == "underlevel"
        else
            miniNextStatus:SetText("Next: none in current view")
            miniNextStatus:SetTextColor(0.75, 0.75, 0.75, 1)
            miniPulse:SetColorTexture(0.45, 0.45, 0.45, 1)
            miniPulseAnimated = false
        end
    end

    local rightControls = CreateFrame("Frame", nil, controlsPanel)
    rightControls:SetPoint("TOPRIGHT", controlsPanel, "TOPRIGHT", -8, -8)
    rightControls:SetSize(90, 86)

    local refreshButton = CreateFrame("Button", nil, rightControls, "UIPanelButtonTemplate")
    refreshButton:SetSize(78, 22)
    refreshButton:SetPoint("TOPRIGHT", rightControls, "TOPRIGHT", 0, 0)
    refreshButton:SetText("Refresh")

    local toggleControlsButton = CreateFrame("Button", nil, rightControls, "UIPanelButtonTemplate")
    toggleControlsButton:SetSize(78, 22)
    toggleControlsButton:SetPoint("TOPRIGHT", refreshButton, "BOTTOMRIGHT", 0, -6)
    toggleControlsButton:SetText("Hide")
    local minimizeButton = CreateFrame("Button", nil, rightControls, "UIPanelButtonTemplate")
    minimizeButton:SetSize(78, 20)
    minimizeButton:SetPoint("TOPRIGHT", toggleControlsButton, "BOTTOMRIGHT", 0, -5)
    minimizeButton:SetText("Mini")
    local logoLabel = rightControls:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    logoLabel:SetPoint("TOP", minimizeButton, "BOTTOM", 0, -6)
    logoLabel:SetText("|cff33d6ffP|r|cff9f7dff+|r|cffff9f40Z|r")

    miniPanel = CreateFrame("Frame", "QuestTreeMiniFrame", UIParent, "BasicFrameTemplateWithInset")
    miniPanel:SetSize(280, 88)
    do
        local point, relativePoint, xOffset, yOffset = loadMiniPanelPosition()
        if point and relativePoint and xOffset and yOffset then
            miniPanel:SetPoint(point, UIParent, relativePoint, xOffset, yOffset)
        else
            miniPanel:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 190)
        end
    end
    miniPanel:SetMovable(true)
    miniPanel:EnableMouse(true)
    miniPanel:RegisterForDrag("LeftButton")
    miniPanel:SetScript("OnDragStart", miniPanel.StartMoving)
    miniPanel:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if type(QuestTreeDebugSnapshot) ~= "table" then
            QuestTreeDebugSnapshot = {}
        end
        local point, _, relativePoint, xOffset, yOffset = self:GetPoint(1)
        QuestTreeDebugSnapshot.miniPanelPosition = {
            point = point or "BOTTOM",
            relativePoint = relativePoint or "BOTTOM",
            x = type(xOffset) == "number" and xOffset or 0,
            y = type(yOffset) == "number" and yOffset or 190,
        }
    end)
    miniPanel.TitleText:SetText("Quest Pulse")
    miniPanel:Hide()

    miniPulse = miniPanel:CreateTexture(nil, "ARTWORK")
    miniPulse:SetSize(10, 10)
    miniPulse:SetPoint("TOPLEFT", miniPanel, "TOPLEFT", 12, -36)
    miniPulse:SetColorTexture(0.45, 0.45, 0.45, 1)
    miniPanel:SetScript("OnUpdate", function()
        if miniPulseAnimated then
            local alpha = 0.45 + 0.55 * (0.5 + 0.5 * math.sin(GetTime() * 4))
            miniPulse:SetAlpha(alpha)
        else
            miniPulse:SetAlpha(1)
        end
    end)

    miniZoneStatus = miniPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    miniZoneStatus:SetPoint("TOPLEFT", miniPanel, "TOPLEFT", 28, -30)
    miniZoneStatus:SetPoint("TOPRIGHT", miniPanel, "TOPRIGHT", -94, -30)
    miniZoneStatus:SetJustifyH("LEFT")
    miniZoneStatus:SetText("Zone: loading...")

    miniNextStatus = miniPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    miniNextStatus:SetPoint("TOPLEFT", miniPanel, "TOPLEFT", 28, -47)
    miniNextStatus:SetPoint("TOPRIGHT", miniPanel, "TOPRIGHT", -94, -47)
    miniNextStatus:SetJustifyH("LEFT")
    miniNextStatus:SetText("Next: loading...")

    local miniOpenButton = CreateFrame("Button", nil, miniPanel, "UIPanelButtonTemplate")
    miniOpenButton:SetSize(64, 20)
    miniOpenButton:SetPoint("TOPRIGHT", miniPanel, "TOPRIGHT", -10, -28)
    miniOpenButton:SetText("Open")
    miniOpenButton:SetScript("OnClick", function()
        miniPanel:Hide()
        panel:Show()
    end)

    local miniNextButton = CreateFrame("Button", nil, miniPanel, "UIPanelButtonTemplate")
    miniNextButton:SetSize(64, 20)
    miniNextButton:SetPoint("TOPRIGHT", miniOpenButton, "BOTTOMRIGHT", 0, -4)
    miniNextButton:SetText("Next")
    miniNextButton:SetScript("OnClick", function()
        miniPanel:Hide()
        if type(addon.State.CycleRecommendation) == "function" then
            addon.State.CycleRecommendation()
        else
            panel:Show()
        end
    end)

    jumpButton = CreateFrame("Button", nil, controlsPanel, "UIPanelButtonTemplate")
    jumpButton:SetSize(50, 22)
    jumpButton:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", 224, -66)
    jumpButton:SetText("Jump")

    searchBox = CreateFrame("EditBox", nil, controlsPanel, "InputBoxTemplate")
    searchBox:SetAutoFocus(false)
    searchBox:SetSize(170, 20)
    searchBox:SetPoint("RIGHT", jumpButton, "LEFT", -6, 0)
    searchBox:SetTextInsets(6, 6, 0, 0)
    searchBox:SetMaxLetters(90)
    searchBox:SetText("")

    underLevelFilter = CreateFrame("CheckButton", nil, controlsPanel, "UICheckButtonTemplate")
    underLevelFilter:SetPoint("TOPLEFT", searchBox, "BOTTOMLEFT", -2, -4)
    underLevelFilter:SetChecked(true)
    if underLevelFilter.text and underLevelFilter.text.SetText then
        underLevelFilter.text:SetText("Under level")
    else
        local underLevelLabel = underLevelFilter:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        underLevelLabel:SetPoint("LEFT", underLevelFilter, "RIGHT", 2, 0)
        underLevelLabel:SetText("Under level")
    end

    lockedFilter = CreateFrame("CheckButton", nil, controlsPanel, "UICheckButtonTemplate")
    lockedFilter:SetPoint("LEFT", underLevelFilter, "RIGHT", 92, 0)
    lockedFilter:SetChecked(true)
    if lockedFilter.text and lockedFilter.text.SetText then
        lockedFilter.text:SetText("Locked")
    else
        local lockedLabel = lockedFilter:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lockedLabel:SetPoint("LEFT", lockedFilter, "RIGHT", 2, 0)
        lockedLabel:SetText("Locked")
    end

    restrictedFilter = CreateFrame("CheckButton", nil, controlsPanel, "UICheckButtonTemplate")
    restrictedFilter:SetPoint("LEFT", lockedFilter, "RIGHT", 92, 0)
    restrictedFilter:SetChecked(false)
    if restrictedFilter.text and restrictedFilter.text.SetText then
        restrictedFilter.text:SetText("Restricted")
    else
        local restrictedLabel = restrictedFilter:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        restrictedLabel:SetPoint("LEFT", restrictedFilter, "RIGHT", 2, 0)
        restrictedLabel:SetText("Restricted")
    end
    if not addon.EnsureQuestEligibilitySupport(db, player) then
        restrictedFilter:Disable()
        restrictedFilter:Hide()
    end
    controlsPanel:SetScript("OnSizeChanged", function()
        applyHeaderTexts()
    end)

    local scroll = CreateFrame("ScrollFrame", nil, panel)
    scroll:SetPoint("TOPLEFT", controlsPanel, "BOTTOMLEFT", 6, -8)
    scroll:SetPoint("BOTTOMRIGHT", -38, 38)
    local canvas = CreateFrame("Frame", nil, scroll)
    canvas:SetSize(1, 1)
    scroll:SetScrollChild(canvas)

    local vertical = createSlider(panel, "VERTICAL")
    vertical:SetWidth(14)
    vertical:SetPoint("TOPLEFT", scroll, "TOPRIGHT", 4, 0)
    vertical:SetPoint("BOTTOMLEFT", scroll, "BOTTOMRIGHT", 4, 0)
    vertical:SetScript("OnValueChanged", function(_, value) scroll:SetVerticalScroll(value) end)

    local horizontal = createSlider(panel, "HORIZONTAL")
    horizontal:SetHeight(14)
    horizontal:SetPoint("TOPLEFT", scroll, "BOTTOMLEFT", 0, -4)
    horizontal:SetPoint("TOPRIGHT", scroll, "BOTTOMRIGHT", 0, -4)
    horizontal:SetScript("OnValueChanged", function(_, value) scroll:SetHorizontalScroll(value) end)

    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(_, delta)
        local slider = IsShiftKeyDown() and horizontal or vertical
        slider:SetValue(slider:GetValue() - delta * 40)
    end)

    local resizeButton = CreateFrame("Button", nil, panel)
    resizeButton:SetSize(16, 16)
    resizeButton:SetPoint("BOTTOMRIGHT", -4, 4)
    resizeButton:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    resizeButton:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    resizeButton:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    resizeButton:SetScript("OnMouseDown", function(_, button)
        if button == "LeftButton" then panel:StartSizing("BOTTOMRIGHT") end
    end)
    resizeButton:SetScript("OnMouseUp", function() panel:StopMovingOrSizing() end)

    local function updateScroll()
        local width, height = scroll:GetWidth(), scroll:GetHeight()
        canvas:SetSize(math.max(canvasWidth, width), math.max(canvasHeight, height))
        local maxX = math.max(0, canvasWidth - width)
        local maxY = math.max(0, canvasHeight - height)
        horizontal:SetMinMaxValues(0, maxX)
        vertical:SetMinMaxValues(0, maxY)
        horizontal:SetShown(maxX > 0)
        vertical:SetShown(maxY > 0)
        horizontal:SetValue(math.min(horizontal:GetValue(), maxX))
        vertical:SetValue(math.min(vertical:GetValue(), maxY))
        scroll:SetHorizontalScroll(horizontal:GetValue())
        scroll:SetVerticalScroll(vertical:GetValue())
    end
    scroll:SetScript("OnSizeChanged", updateScroll)

    local function setControlsCollapsed(collapsed)
        controlsCollapsed = collapsed and true or false
        controlsPanel:SetHeight(controlsCollapsed and 34 or 132)
        toggleControlsButton:SetText(controlsCollapsed and "Show" or "Hide")

        if controlsCollapsed then
            refreshButton:Hide()
            minimizeButton:Hide()
            logoLabel:Hide()
            heading:Hide()
            lockedFilter:Hide()
            underLevelFilter:Hide()
            if restrictedFilter then restrictedFilter:Hide() end
            jumpButton:Hide()
            searchBox:Hide()
            questCountStatus:Hide()
            chainProgressStatus:Hide()
            recommendationsStatus:Hide()
            legendStatus:Hide()
            if zoneDropdown then zoneDropdown:Hide() end
            if zoneFilterBox then zoneFilterBox:Hide() end
            if zoneSelectorLabel then zoneSelectorLabel:Hide() end
            toggleControlsButton:ClearAllPoints()
            toggleControlsButton:SetPoint("TOPRIGHT", rightControls, "TOPRIGHT", 0, 0)
        else
            refreshButton:Show()
            minimizeButton:Show()
            logoLabel:Show()
            heading:Show()
            lockedFilter:Show()
            underLevelFilter:Show()
            if restrictedFilter and addon.State.eligibilitySupported ~= false then restrictedFilter:Show() end
            jumpButton:Show()
            searchBox:Show()
            questCountStatus:Show()
            chainProgressStatus:Show()
            recommendationsStatus:Show()
            legendStatus:Show()
            if zoneDropdown then zoneDropdown:Show() end
            if zoneFilterBox then zoneFilterBox:Show() end
            if zoneSelectorLabel then zoneSelectorLabel:Show() end
            toggleControlsButton:ClearAllPoints()
            toggleControlsButton:SetPoint("TOPRIGHT", refreshButton, "BOTTOMRIGHT", 0, -6)
        end
        applyHeaderTexts()
        updateScroll()
    end
    toggleControlsButton:SetScript("OnClick", function()
        setControlsCollapsed(not controlsCollapsed)
    end)
    minimizeButton:SetScript("OnClick", function()
        updateMiniPanelContent()
        panel:Hide()
        miniPanel:Show()
    end)

    local function normalizeZoneName(zoneID)
        local name = C_Map and C_Map.GetAreaInfo and C_Map.GetAreaInfo(zoneID)
        if name and name ~= "" then
            return name
        end
        return "Zone " .. zoneID
    end

    local zoneToContinent = {
        [1411] = "Kalimdor", [1412] = "Kalimdor", [1413] = "Kalimdor", [1438] = "Kalimdor", [1439] = "Kalimdor",
        [1440] = "Kalimdor", [1441] = "Kalimdor", [1442] = "Kalimdor", [1443] = "Kalimdor", [1444] = "Kalimdor",
        [1445] = "Kalimdor", [1446] = "Kalimdor", [1447] = "Kalimdor", [1448] = "Kalimdor", [1449] = "Kalimdor",
        [1450] = "Kalimdor", [1451] = "Kalimdor", [1452] = "Kalimdor", [1454] = "Kalimdor", [1456] = "Kalimdor",
        [1457] = "Kalimdor",
        [1416] = "Eastern Kingdoms", [1417] = "Eastern Kingdoms", [1418] = "Eastern Kingdoms", [1419] = "Eastern Kingdoms",
        [1420] = "Eastern Kingdoms", [1421] = "Eastern Kingdoms", [1422] = "Eastern Kingdoms", [1423] = "Eastern Kingdoms",
        [1424] = "Eastern Kingdoms", [1425] = "Eastern Kingdoms", [1426] = "Eastern Kingdoms", [1427] = "Eastern Kingdoms",
        [1428] = "Eastern Kingdoms", [1429] = "Eastern Kingdoms", [1430] = "Eastern Kingdoms", [1431] = "Eastern Kingdoms",
        [1432] = "Eastern Kingdoms", [1433] = "Eastern Kingdoms", [1434] = "Eastern Kingdoms", [1435] = "Eastern Kingdoms",
        [1436] = "Eastern Kingdoms", [1437] = "Eastern Kingdoms", [1453] = "Eastern Kingdoms", [1455] = "Eastern Kingdoms",
        [1458] = "Eastern Kingdoms",
    }

    local continentNameByMapID = {
        [1414] = "Kalimdor",
        [1415] = "Eastern Kingdoms",
        [1945] = "Outland",
        [113] = "Northrend",
        [424] = "Pandaria",
        [572] = "Draenor",
        [619] = "Broken Isles",
        [875] = "Kul Tiras",
        [876] = "Zandalar",
        [1550] = "Shadowlands",
        [1978] = "Dragon Isles",
    }

    local function getZoneContinentKey(zoneID)
        if zoneToContinent[zoneID] then
            return zoneToContinent[zoneID]
        end
        if C_Map and C_Map.GetMapInfo then
            local mapID = zoneID
            for _ = 1, 8 do
                local mapInfo = C_Map.GetMapInfo(mapID)
                if not mapInfo then
                    break
                end
                if continentNameByMapID[mapInfo.mapID] then
                    return continentNameByMapID[mapInfo.mapID]
                end
                local mapName = type(mapInfo.name) == "string" and string.lower(mapInfo.name) or ""
                if mapName == "kalimdor" then return "Kalimdor" end
                if mapName == "eastern kingdoms" then return "Eastern Kingdoms" end
                if mapName == "outland" then return "Outland" end
                if mapName == "northrend" then return "Northrend" end
                if mapName == "pandaria" then return "Pandaria" end
                if mapName == "draenor" then return "Draenor" end
                if mapName == "broken isles" then return "Broken Isles" end
                if mapName == "kul tiras" then return "Kul Tiras" end
                if mapName == "zandalar" then return "Zandalar" end
                if mapName == "shadowlands" then return "Shadowlands" end
                if mapName == "dragon isles" then return "Dragon Isles" end
                if not mapInfo.parentMapID or mapInfo.parentMapID <= 0 or mapInfo.parentMapID == mapID then
                    break
                end
                mapID = mapInfo.parentMapID
            end
        end
        return "Other"
    end

    local function getZoneFilterQuery()
        if not zoneFilterBox then
            return ""
        end
        local rawText = zoneFilterBox:GetText() or ""
        local trimmed = string.gsub(rawText, "^%s*(.-)%s*$", "%1")
        return string.lower(trimmed)
    end

    local function rebuildFilteredZoneIDs()
        filteredZoneIDs = {}
        local query = getZoneFilterQuery()
        if query == "" then
            return
        end
        for _, zoneID in ipairs(sortedZoneIDs) do
            local loweredName = string.lower(zoneNames[zoneID] or "")
            if string.find(loweredName, query, 1, true) then
                filteredZoneIDs[#filteredZoneIDs + 1] = zoneID
            end
        end
    end

    local function buildZoneCatalog()
        if type(db.QuestPointers) ~= "table" then
            error("Questie database is still initializing (QuestPointers unavailable).")
        end
        zoneQuestMap = zones.GetZonesWithQuests(false) or {}
        graphCacheByVersion = {}
        extractionCache = {}
        layoutCache = {}
        zoneCatalogGeneration = zoneCatalogGeneration + 1
        zoneNames = {}
        sortedZoneIDs = {}
        zoneContinentByID = {}
        continentZonesByKey = {}
        sortedContinentKeys = {}
        for zoneID, questIDs in pairs(zoneQuestMap) do
            if type(zoneID) == "number" and zoneID > 0 and type(questIDs) == "table" and next(questIDs) then
                zoneNames[zoneID] = normalizeZoneName(zoneID)
                sortedZoneIDs[#sortedZoneIDs + 1] = zoneID
            end
        end
        table.sort(sortedZoneIDs, function(a, b)
            local zoneA = zoneNames[a]
            local zoneB = zoneNames[b]
            if zoneA == zoneB then
                return a < b
            end
            return zoneA < zoneB
        end)
        if #sortedZoneIDs == 0 then
            error("Questie returned no zone quest data.")
        end
        for _, zoneID in ipairs(sortedZoneIDs) do
            local continentKey = getZoneContinentKey(zoneID)
            zoneContinentByID[zoneID] = continentKey
            continentZonesByKey[continentKey] = continentZonesByKey[continentKey] or {}
            continentZonesByKey[continentKey][#continentZonesByKey[continentKey] + 1] = zoneID
        end
        local preferredOrder = {
            "Kalimdor",
            "Eastern Kingdoms",
            "Outland",
            "Northrend",
            "Pandaria",
            "Draenor",
            "Broken Isles",
            "Kul Tiras",
            "Zandalar",
            "Dragon Isles",
            "Shadowlands",
            "Other",
        }
        local continentSeen = {}
        for _, continentKey in ipairs(preferredOrder) do
            if continentZonesByKey[continentKey] and not continentSeen[continentKey] then
                continentSeen[continentKey] = true
                sortedContinentKeys[#sortedContinentKeys + 1] = continentKey
            end
        end
        local extras = {}
        for continentKey in pairs(continentZonesByKey) do
            if not continentSeen[continentKey] then
                extras[#extras + 1] = continentKey
            end
        end
        table.sort(extras)
        for _, continentKey in ipairs(extras) do
            sortedContinentKeys[#sortedContinentKeys + 1] = continentKey
        end
        rebuildFilteredZoneIDs()
    end

    local updateCanvasAnimationScript

    local function clearTree()
        for id, node in pairs(nodes) do
            node.button:Hide()
            node.button:SetScript("OnUpdate", nil)
            animatedNodes[id] = nil
        end
        for _, connection in ipairs(connections) do
            if connection.line then connection.line:Hide() end
        end
        nodes, connections = {}, {}
        updateCanvasAnimationScript()
    end

    local function countEntries(map)
        local count = 0
        for _ in pairs(map) do
            count = count + 1
        end
        return count
    end

    local function trimPools(activeNodeIDs, activeLineKeys)
        local nodeCount = countEntries(nodePoolByQuestID)
        if nodeCount > maxNodePoolSize then
            local candidates = {}
            for questID in pairs(nodePoolByQuestID) do
                if not activeNodeIDs[questID] then
                    candidates[#candidates + 1] = questID
                end
            end
            table.sort(candidates, function(leftID, rightID)
                local leftStamp = nodePoolLastUsed[leftID] or 0
                local rightStamp = nodePoolLastUsed[rightID] or 0
                if leftStamp ~= rightStamp then
                    return leftStamp < rightStamp
                end
                return leftID < rightID
            end)
            local removeCount = math.min(#candidates, nodeCount - maxNodePoolSize)
            for index = 1, removeCount do
                local questID = candidates[index]
                local node = nodePoolByQuestID[questID]
                if node and node.button then
                    node.button:SetScript("OnClick", nil)
                    node.button:SetScript("OnEnter", nil)
                    node.button:SetScript("OnLeave", nil)
                    node.button:SetScript("OnUpdate", nil)
                    node.button:Hide()
                end
                nodePoolByQuestID[questID] = nil
                nodePoolLastUsed[questID] = nil
            end
        end

        local lineCount = countEntries(linePoolByEdgeKey)
        if lineCount > maxLinePoolSize then
            local candidates = {}
            for edgeKey in pairs(linePoolByEdgeKey) do
                if not activeLineKeys[edgeKey] then
                    candidates[#candidates + 1] = edgeKey
                end
            end
            table.sort(candidates, function(leftKey, rightKey)
                local leftStamp = linePoolLastUsed[leftKey] or 0
                local rightStamp = linePoolLastUsed[rightKey] or 0
                if leftStamp ~= rightStamp then
                    return leftStamp < rightStamp
                end
                return leftKey < rightKey
            end)
            local removeCount = math.min(#candidates, lineCount - maxLinePoolSize)
            for index = 1, removeCount do
                local edgeKey = candidates[index]
                local connection = linePoolByEdgeKey[edgeKey]
                if connection and connection.line then
                    connection.line:Hide()
                end
                linePoolByEdgeKey[edgeKey] = nil
                linePoolLastUsed[edgeKey] = nil
            end
        end
    end

    updateCanvasAnimationScript = function()
        if not canvas then
            return
        end
        if next(animatedNodes) then
            canvas:SetScript("OnUpdate", function()
                local alpha = 0.35 + 0.65 * (0.5 + 0.5 * math.sin(GetTime() * 4))
                for _, node in pairs(animatedNodes) do
                    local textures = node.state == "active" and node.border or node.dashes
                    for _, texture in ipairs(textures) do
                        texture:SetAlpha(alpha)
                    end
                    if node.state == "active" then
                        node.glow:SetAlpha(alpha)
                    end
                end
            end)
        else
            canvas:SetScript("OnUpdate", nil)
        end
    end

    local function getConnectionKey(parentID, childID)
        return tostring(parentID) .. ":" .. tostring(childID)
    end

    local function acquireConnection(parentID, childID)
        local key = getConnectionKey(parentID, childID)
        local connection = linePoolByEdgeKey[key]
        if not connection then
            if not canvas.CreateLine then
                return nil
            end
            local line = canvas:CreateLine(nil, "ARTWORK")
            line:SetThickness(2)
            connection = { line = line, parentID = parentID, childID = childID }
            linePoolByEdgeKey[key] = connection
        end
        connection.parentID = parentID
        connection.childID = childID
        linePoolLastUsed[key] = poolGeneration
        return connection
    end

    local showNodeTooltip

    local function syncNodeVisualDimensions(node)
        local desiredWidth = addon.Config.nodeWidth
        local desiredHeight = addon.Config.nodeHeight
        if node.button:GetWidth() ~= desiredWidth or node.button:GetHeight() ~= desiredHeight then
            node.button:SetSize(desiredWidth, desiredHeight)
        end
        if node.dashWidth ~= desiredWidth or node.dashHeight ~= desiredHeight then
            node.dashes = createDashedBorder(node.button, node.dashes, desiredWidth, desiredHeight)
            node.dashWidth = desiredWidth
            node.dashHeight = desiredHeight
        end
    end

    local function acquireNode(id)
        local node = nodePoolByQuestID[id]
        if node then
            syncNodeVisualDimensions(node)
            nodePoolLastUsed[id] = poolGeneration
            return node
        end

        local button = CreateFrame("Button", nil, canvas)
        button:SetSize(addon.Config.nodeWidth, addon.Config.nodeHeight)
        local background = button:CreateTexture(nil, "BACKGROUND")
        background:SetAllPoints()
        local glow = button:CreateTexture(nil, "BACKGROUND", nil, -1)
        glow:SetPoint("TOPLEFT", -4, 4)
        glow:SetPoint("BOTTOMRIGHT", 4, -4)
        glow:SetColorTexture(1, 0.35, 0.05, 0.45)
        glow:Hide()
        local selectionGlow = button:CreateTexture(nil, "OVERLAY")
        selectionGlow:SetPoint("TOPLEFT", -5, 5)
        selectionGlow:SetPoint("BOTTOMRIGHT", 5, -5)
        selectionGlow:SetColorTexture(0.25, 0.9, 1, 0.32)
        selectionGlow:Hide()
        local title = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        title:SetPoint("TOPLEFT", 6, -6)
        title:SetPoint("TOPRIGHT", -6, -6)
        title:SetHeight(18)
        title:SetWordWrap(false)
        if title.SetMaxLines then title:SetMaxLines(1) end
        local info = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        info:SetPoint("TOPLEFT", 6, -26)
        info:SetPoint("TOPRIGHT", -6, -26)
        info:SetHeight(24)
        info:SetJustifyH("LEFT")
        info:SetWordWrap(false)
        if info.SetMaxLines then info:SetMaxLines(1) end
        local status = button:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        status:SetPoint("BOTTOMLEFT", 6, 6)
        status:SetPoint("BOTTOMRIGHT", -6, 6)
        status:SetWordWrap(false)
        if status.SetMaxLines then status:SetMaxLines(1) end
        local restrictionIcon = button:CreateTexture(nil, "OVERLAY")
        restrictionIcon:SetSize(8, 8)
        restrictionIcon:SetPoint("BOTTOMLEFT", button, "BOTTOMLEFT", 4, 4)
        restrictionIcon:SetColorTexture(addon.Config.colors.restricted[1], addon.Config.colors.restricted[2], addon.Config.colors.restricted[3], 1)
        restrictionIcon:Hide()
        node = {
            id = id,
            button = button,
            background = background,
            glow = glow,
            selectionGlow = selectionGlow,
            restrictionIcon = restrictionIcon,
            title = title,
            info = info,
            status = status,
            border = createBorder(button),
            dashes = createDashedBorder(button),
            dashWidth = addon.Config.nodeWidth,
            dashHeight = addon.Config.nodeHeight,
            state = "unknown",
            reason = "Quest data has not been loaded.",
            restrictionDetail = nil,
        }

        button:SetScript("OnClick", function()
            local level = node.quest and (node.quest.requiredLevel or node.quest.minLevel) or "unknown"
            local stepText = (node.step and node.totalSteps) and (", step: " .. node.step .. "/" .. node.totalSteps) or ""
            selectedQuestID = id
            for otherID, otherNode in pairs(nodes) do
                if otherNode.selectionGlow then
                    if otherID == selectedQuestID then
                        otherNode.selectionGlow:Show()
                    else
                        otherNode.selectionGlow:Hide()
                    end
                end
            end
            local questieSuffixParts = {}
            if node.state == "active" and type(addon.FocusQuestInQuestie) == "function" then
                local focused, focusReason = addon.FocusQuestInQuestie(id, node.quest)
                if focused then
                    questieSuffixParts[#questieSuffixParts + 1] = "focus set"
                elseif focusReason and focusReason ~= "" then
                    questieSuffixParts[#questieSuffixParts + 1] = "focus unavailable: " .. focusReason
                end

                if IsShiftKeyDown and IsShiftKeyDown() and type(addon.ShowQuestOnMapInQuestie) == "function" then
                    local shown, mapReason = addon.ShowQuestOnMapInQuestie(id, node.quest)
                    if shown then
                        questieSuffixParts[#questieSuffixParts + 1] = "map focused"
                    elseif mapReason and mapReason ~= "" then
                        questieSuffixParts[#questieSuffixParts + 1] = "map unavailable: " .. mapReason
                    end
                end
            end
            local questieFocusSuffix = ""
            if #questieSuffixParts > 0 then
                questieFocusSuffix = " - Questie " .. table.concat(questieSuffixParts, ", ")
            end
            addon.Notify((node.quest and node.quest.name or ("Quest " .. id)) .. " (ID " .. id
                .. ") - " .. addon.Config.labels[node.state] .. ", minimum level: " .. level
                .. ", " .. addon.FormatQuestInfo(node.quest, id)
                .. stepText
                .. (node.reason and (" - " .. node.reason) or "")
                .. questieFocusSuffix)
        end)
        button:SetScript("OnEnter", function()
            showNodeTooltip(button, node, id)
        end)
        button:SetScript("OnLeave", function()
            if GameTooltip then
                GameTooltip:Hide()
            end
        end)
        button:SetScript("OnUpdate", nil)

        nodePoolByQuestID[id] = node
        nodePoolLastUsed[id] = poolGeneration
        return node
    end

    local function addChildCandidate(childrenByQuest, parentID, childID)
        if type(parentID) ~= "number" or parentID == 0 or parentID == childID then
            return
        end
        childrenByQuest[parentID] = childrenByQuest[parentID] or {}
        childrenByQuest[parentID][childID] = true
    end

    local buildZoneLayout

    local function getGraphVersionKey()
        return tostring(db.QuestPointers) .. "|" .. tostring(zoneCatalogGeneration)
    end

    local function getAnchorCacheKey(anchor)
        -- TODO: support "quest"/"chain" extraction anchors; currently only "zone" is implemented.
        if anchor.type == "zone" then
            return "zone:" .. tostring(anchor.zoneID)
        elseif anchor.type == "quest" then
            return "quest:" .. tostring(anchor.questID)
        elseif anchor.type == "chain" then
            return "chain:" .. tostring(anchor.rootQuestID)
        end
        return tostring(anchor.type)
    end

    local function getExtractionCacheKey(graphVersionKey, anchor, filters)
        return graphVersionKey
            .. "|" .. getAnchorCacheKey(anchor)
            .. "|locked=" .. tostring(filters.showLocked)
            .. "|under=" .. tostring(filters.showUnderLevel)
            .. "|restricted=" .. tostring(filters.showRestricted)
            .. "|state=" .. tostring(stateGeneration)
    end

    local function buildGlobalQuestGraph()
        local graph = {
            nodes = {},
            edges = {},
            parentsByQuest = {},
            childrenByQuest = {},
            questZones = {},
            questIDsByZone = {},
        }
        local allQuestIDs = {}
        for zoneID, zoneQuests in pairs(zoneQuestMap) do
            if type(zoneID) == "number" and zoneID > 0 and type(zoneQuests) == "table" then
                graph.questIDsByZone[zoneID] = {}
                for questID in pairs(zoneQuests) do
                    if type(questID) == "number" and questID > 0 then
                        allQuestIDs[questID] = true
                        graph.questZones[questID] = graph.questZones[questID] or {}
                        graph.questZones[questID][zoneID] = true
                        graph.questIDsByZone[zoneID][questID] = true
                    end
                end
            end
        end
        if type(db.QuestPointers) == "table" then
            for questID in pairs(db.QuestPointers) do
                if type(questID) == "number" and questID > 0 then
                    allQuestIDs[questID] = true
                end
            end
        end
        for questID in pairs(allQuestIDs) do
            graph.nodes[questID] = db.GetQuest(questID)
            graph.parentsByQuest[questID] = graph.parentsByQuest[questID] or {}
            graph.childrenByQuest[questID] = graph.childrenByQuest[questID] or {}
        end

        local edgeSeen = {}
        local function addEdge(parentID, childID, edgeType)
            if type(parentID) ~= "number" or type(childID) ~= "number" or parentID <= 0 or childID <= 0 or parentID == childID then
                return
            end
            if not allQuestIDs[parentID] or not allQuestIDs[childID] then
                return
            end
            local edgeKey = tostring(parentID) .. ">" .. tostring(childID) .. ":" .. edgeType
            if edgeSeen[edgeKey] then
                return
            end
            edgeSeen[edgeKey] = true
            graph.edges[#graph.edges + 1] = { parentID = parentID, childID = childID, type = edgeType }
            graph.parentsByQuest[childID][parentID] = true
            graph.childrenByQuest[parentID][childID] = true
        end

        for questID in pairs(allQuestIDs) do
            local preQuestSingle = db.QueryQuestSingle(questID, "preQuestSingle")
            if type(preQuestSingle) == "table" then
                for _, parentID in ipairs(preQuestSingle) do
                    addEdge(parentID, questID, "preSingle")
                end
            end
            local preQuestGroup = db.QueryQuestSingle(questID, "preQuestGroup")
            if type(preQuestGroup) == "table" then
                for _, parentID in ipairs(preQuestGroup) do
                    addEdge(math.abs(parentID), questID, "preGroup")
                end
            end
            local nextQuestInChain = db.QueryQuestSingle(questID, "nextQuestInChain")
            if type(nextQuestInChain) == "number" and nextQuestInChain > 0 then
                addEdge(questID, nextQuestInChain, "chainNext")
            end
        end

        return graph
    end

    local function getGlobalGraph(graphVersionKey)
        local cached = graphCacheByVersion[graphVersionKey]
        if cached then
            return cached
        end
        local graph = buildGlobalQuestGraph()
        graphCacheByVersion[graphVersionKey] = graph
        return graph
    end

    local function buildCompletedSet(candidateQuestIDs)
        local completedSet = {}
        if not C_QuestLog or not C_QuestLog.IsQuestFlaggedCompleted then
            return completedSet
        end
        for questID in pairs(candidateQuestIDs) do
            completedSet[questID] = C_QuestLog.IsQuestFlaggedCompleted(questID) and true or false
        end
        return completedSet
    end

    local function extract(anchor, graph, completedSet, filters)
        -- TODO: extend extract() for "quest"/"chain" anchors once targeted tree views are implemented.
        if anchor.type ~= "zone" then
            error("Unsupported extraction anchor: " .. tostring(anchor.type))
        end
        local zoneID = anchor.zoneID
        local zoneQuests = graph.questIDsByZone[zoneID]
        if not zoneQuests or not next(zoneQuests) then
            error("No quests found for selected zone.")
        end

        local questSet = {}
        local questStateByID = {}
        local questReasonByID = {}
        local questDataByID = {}
        local totalQuestCount = 0
        for questID in pairs(zoneQuests) do
            totalQuestCount = totalQuestCount + 1
            local quest, state, reason = addon.GetQuestState(db, questID, completedSet)
            questStateByID[questID] = state
            questReasonByID[questID] = reason
            questDataByID[questID] = quest or graph.nodes[questID]
            if (state ~= "locked" or filters.showLocked)
                and (state ~= "underlevel" or filters.showUnderLevel)
                and (state ~= "restricted" or filters.showRestricted) then
                questSet[questID] = true
            end
        end

        if not next(questSet) then
            return {
                nodes = {},
                edges = {},
                roots = {},
                chainLengthByRoot = {},
                criticalQuestSet = {},
                rootRank = {},
                bestRootByQuest = {},
                parentsByQuest = {},
                childrenByQuest = {},
                questStateByID = questStateByID,
                questReasonByID = questReasonByID,
                questDataByID = questDataByID,
                shownQuestCount = 0,
                totalQuestCount = totalQuestCount,
                zoneName = zoneNames[zoneID] or ("Zone " .. zoneID),
                emptyMessage = "No quests match current filters.",
            }
        end

        local questIDs = {}
        for questID in pairs(questSet) do
            questIDs[#questIDs + 1] = questID
        end
        table.sort(questIDs)

        local parentsByQuest = {}
        local childrenByQuest = {}
        local edges = {}
        local edgeSeen = {}
        for _, questID in ipairs(questIDs) do
            parentsByQuest[questID] = {}
            childrenByQuest[questID] = {}
        end
        for _, questID in ipairs(questIDs) do
            for parentID in pairs(graph.parentsByQuest[questID] or {}) do
                if questSet[parentID] then
                    parentsByQuest[questID][parentID] = true
                    addChildCandidate(childrenByQuest, parentID, questID)
                    local edgeKey = tostring(parentID) .. ">" .. tostring(questID)
                    if not edgeSeen[edgeKey] then
                        edgeSeen[edgeKey] = true
                        edges[#edges + 1] = { parentID = parentID, childID = questID }
                    end
                end
            end
        end

        local roots = {}
        for _, questID in ipairs(questIDs) do
            if not next(parentsByQuest[questID]) then
                roots[#roots + 1] = questID
            end
        end

        local longestChainFromNode = {}
        local function getLongestChainLength(questID, visiting)
            local cached = longestChainFromNode[questID]
            if cached ~= nil then
                return cached
            end
            if visiting[questID] then
                return 1
            end
            visiting[questID] = true
            local longest = 1
            for childID in pairs(childrenByQuest[questID] or {}) do
                longest = math.max(longest, 1 + getLongestChainLength(childID, visiting))
            end
            visiting[questID] = nil
            longestChainFromNode[questID] = longest
            return longest
        end
        for _, questID in ipairs(questIDs) do
            getLongestChainLength(questID, {})
        end

        local chainLengthByRoot = {}
        for _, rootID in ipairs(roots) do
            chainLengthByRoot[rootID] = getLongestChainLength(rootID, {})
        end
        local function getQuestName(questID)
            local quest = questDataByID[questID] or graph.nodes[questID]
            return (quest and quest.name) or ("Quest " .. questID)
        end
        table.sort(roots, function(leftID, rightID)
            local leftLength = chainLengthByRoot[leftID] or 1
            local rightLength = chainLengthByRoot[rightID] or 1
            if leftLength ~= rightLength then
                return leftLength > rightLength
            end
            local leftName = getQuestName(leftID)
            local rightName = getQuestName(rightID)
            if leftName == rightName then
                return leftID < rightID
            end
            return leftName < rightName
        end)
        local rootRank = {}
        for index, rootID in ipairs(roots) do
            rootRank[rootID] = index
        end

        local rootsByQuest = {}
        local function collectRootsForQuest(questID, visiting)
            local cached = rootsByQuest[questID]
            if cached ~= nil then
                return cached
            end
            if visiting[questID] then
                return {}
            end
            visiting[questID] = true
            local parentSet = parentsByQuest[questID] or {}
            local rootsSet = {}
            local hasParent = false
            for parentID in pairs(parentSet) do
                hasParent = true
                local parentRoots = collectRootsForQuest(parentID, visiting)
                for rootID in pairs(parentRoots) do
                    rootsSet[rootID] = true
                end
            end
            if not hasParent then
                rootsSet[questID] = true
            end
            visiting[questID] = nil
            rootsByQuest[questID] = rootsSet
            return rootsSet
        end

        local bestRootByQuest = {}
        for _, questID in ipairs(questIDs) do
            local candidates = collectRootsForQuest(questID, {})
            local bestRootID
            local bestLength = -1
            local bestRank = 999999
            for rootID in pairs(candidates) do
                local length = chainLengthByRoot[rootID] or 1
                local rank = rootRank[rootID] or 999999
                if length > bestLength or (length == bestLength and rank < bestRank) then
                    bestRootID = rootID
                    bestLength = length
                    bestRank = rank
                end
            end
            bestRootByQuest[questID] = bestRootID
        end

        local criticalQuestSet = {}
        local activeQuestIDs = {}
        for _, questID in ipairs(questIDs) do
            if questStateByID[questID] == "active" then
                activeQuestIDs[#activeQuestIDs + 1] = questID
            end
        end
        if #activeQuestIDs > 0 then
            local function markAncestors(questID)
                if criticalQuestSet[questID] then
                    return
                end
                criticalQuestSet[questID] = true
                for parentID in pairs(parentsByQuest[questID] or {}) do
                    markAncestors(parentID)
                end
            end
            local function markDescendants(questID)
                if criticalQuestSet[questID] then
                    return
                end
                criticalQuestSet[questID] = true
                for childID in pairs(childrenByQuest[questID] or {}) do
                    markDescendants(childID)
                end
            end
            for _, questID in ipairs(activeQuestIDs) do
                markAncestors(questID)
                for childID in pairs(childrenByQuest[questID] or {}) do
                    markDescendants(childID)
                end
            end
        elseif #roots > 0 then
            local primaryRootID = roots[1]
            local currentID = primaryRootID
            while currentID and not criticalQuestSet[currentID] do
                criticalQuestSet[currentID] = true
                local nextChildID
                local nextChildLength = -1
                for childID in pairs(childrenByQuest[currentID] or {}) do
                    if bestRootByQuest[childID] == primaryRootID then
                        local childLength = longestChainFromNode[childID] or 1
                        if childLength > nextChildLength or (childLength == nextChildLength and childID < (nextChildID or childID + 1)) then
                            nextChildLength = childLength
                            nextChildID = childID
                        end
                    end
                end
                currentID = nextChildID
            end
        end

        return {
            nodes = questSet,
            edges = edges,
            roots = roots,
            chainLengthByRoot = chainLengthByRoot,
            criticalQuestSet = criticalQuestSet,
            rootRank = rootRank,
            bestRootByQuest = bestRootByQuest,
            parentsByQuest = parentsByQuest,
            childrenByQuest = childrenByQuest,
            questStateByID = questStateByID,
            questReasonByID = questReasonByID,
            questDataByID = questDataByID,
            shownQuestCount = #questIDs,
            totalQuestCount = totalQuestCount,
            zoneName = zoneNames[zoneID] or ("Zone " .. zoneID),
            questIDs = questIDs,
        }
    end

    local function layout(subgraph, config)
        if subgraph.emptyMessage then
            return {
                positions = {},
                width = config.nodeWidth + 2 * config.margin,
                height = config.nodeHeight + 2 * config.margin,
                tree = {},
            }
        end

        local questIDs = subgraph.questIDs
        local parentsByQuest = subgraph.parentsByQuest
        local childrenByQuest = subgraph.childrenByQuest
        local rootRank = subgraph.rootRank
        local bestRootByQuest = subgraph.bestRootByQuest
        local chainLengthByRoot = subgraph.chainLengthByRoot
        local criticalQuestSet = subgraph.criticalQuestSet
        local function getQuestName(questID)
            local quest = subgraph.questDataByID[questID]
            return (quest and quest.name) or ("Quest " .. questID)
        end

        local localDepthCache = {}
        local function computeDisplayDepth(questID, visiting)
            local cached = localDepthCache[questID]
            if cached ~= nil then
                return cached
            end
            if visiting[questID] then
                return 1
            end
            visiting[questID] = true
            local parentSet = parentsByQuest[questID] or {}
            local depth = 1
            for parentID in pairs(parentSet) do
                depth = math.max(depth, computeDisplayDepth(parentID, visiting) + 1)
            end
            visiting[questID] = nil
            localDepthCache[questID] = depth
            return depth
        end

        local depthByQuest = {}
        local maxDepth = 1
        for _, questID in ipairs(questIDs) do
            local depth = computeDisplayDepth(questID, {})
            depthByQuest[questID] = depth
            if depth > maxDepth then
                maxDepth = depth
            end
        end
        local columns = {}
        for _, questID in ipairs(questIDs) do
            local depth = depthByQuest[questID]
            columns[depth] = columns[depth] or {}
            columns[depth][#columns[depth] + 1] = questID
        end
        for _, questColumn in pairs(columns) do
            table.sort(questColumn, function(leftID, rightID)
                local leftName = getQuestName(leftID)
                local rightName = getQuestName(rightID)
                if leftName == rightName then
                    return leftID < rightID
                end
                return leftName < rightName
            end)
        end

        local function rebuildPositions()
            local positions = {}
            for depth = 1, maxDepth do
                local questColumn = columns[depth] or {}
                for index, questID in ipairs(questColumn) do
                    positions[questID] = index
                end
            end
            return positions
        end

        local function getNeighborScore(questID, neighbors, positions, fallbackIndex)
            local total = 0
            local count = 0
            for neighborID in pairs(neighbors or {}) do
                local position = positions[neighborID]
                if position ~= nil then
                    total = total + position
                    count = count + 1
                end
            end
            if count > 0 then
                return total / count
            end
            return fallbackIndex
        end

        local function reorderColumn(depth, neighborResolver, positions)
            local questColumn = columns[depth] or {}
            local baseIndex = {}
            for index, questID in ipairs(questColumn) do
                baseIndex[questID] = index
            end
            table.sort(questColumn, function(leftID, rightID)
                local leftScore = getNeighborScore(leftID, neighborResolver(leftID), positions, baseIndex[leftID])
                local rightScore = getNeighborScore(rightID, neighborResolver(rightID), positions, baseIndex[rightID])
                if leftScore ~= rightScore then
                    return leftScore < rightScore
                end
                if baseIndex[leftID] ~= baseIndex[rightID] then
                    return baseIndex[leftID] < baseIndex[rightID]
                end
                local leftName = getQuestName(leftID)
                local rightName = getQuestName(rightID)
                if leftName == rightName then
                    return leftID < rightID
                end
                return leftName < rightName
            end)
        end

        local sweepCount = 2
        for _ = 1, sweepCount do
            local positions = rebuildPositions()
            for depth = 2, maxDepth do
                reorderColumn(depth, function(questID) return parentsByQuest[questID] end, positions)
            end
            positions = rebuildPositions()
            for depth = maxDepth - 1, 1, -1 do
                reorderColumn(depth, function(questID) return childrenByQuest[questID] end, positions)
            end
        end

        if columns[1] then
            table.sort(columns[1], function(leftID, rightID)
                local left = rootRank[leftID] or 999999
                local right = rootRank[rightID] or 999999
                if left ~= right then
                    return left < right
                end
                return leftID < rightID
            end)
        end

        local function getParentAverageRow(questID, rowByQuest)
            local parentSet = parentsByQuest[questID] or {}
            local total = 0
            local count = 0
            for parentID in pairs(parentSet) do
                local row = rowByQuest[parentID]
                if row ~= nil then
                    total = total + row
                    count = count + 1
                end
            end
            if count > 0 then
                return total / count, true
            end
            return nil, false
        end

        local function nearestFreeRow(desiredRow, occupiedRows)
            local target = math.floor((desiredRow or 0) + 0.5)
            if target < 0 then target = 0 end
            if not occupiedRows[target] then
                return target
            end
            local offset = 1
            while true do
                local above = target - offset
                if above >= 0 and not occupiedRows[above] then
                    return above
                end
                local below = target + offset
                if not occupiedRows[below] then
                    return below
                end
                offset = offset + 1
            end
        end

        local tree = {}
        local rowByQuest = {}
        local nextRootRow = 0
        local maxRow = 0
        for depth = 1, maxDepth do
            local questColumn = columns[depth] or {}
            local occupiedRows = {}
            for _, questID in ipairs(questColumn) do
                local preferredRow, hasParent = getParentAverageRow(questID, rowByQuest)
                if not hasParent then
                    preferredRow = nextRootRow
                    nextRootRow = nextRootRow + 1
                end
                local row = nearestFreeRow(preferredRow, occupiedRows)
                occupiedRows[row] = true
                rowByQuest[questID] = row
                if row > maxRow then
                    maxRow = row
                end

                local children = {}
                for childID in pairs(childrenByQuest[questID] or {}) do
                    children[#children + 1] = childID
                end
                table.sort(children)
                local rootID = bestRootByQuest[questID]
                local totalSteps = rootID and (chainLengthByRoot[rootID] or 1) or depth
                local step = depth
                if step < 1 then step = 1 end
                if step > totalSteps then step = totalSteps end
                tree[questID] = {
                    x = depth - 1,
                    y = -row,
                    next = children,
                    step = step,
                    totalSteps = totalSteps,
                    rootID = rootID,
                    chainLength = rootID and (chainLengthByRoot[rootID] or totalSteps) or totalSteps,
                    rootRank = rootRank[rootID] or 999999,
                    rootName = rootID and getQuestName(rootID) or getQuestName(questID),
                    isCriticalPath = criticalQuestSet[questID] and true or false,
                }
            end
        end

        return {
            positions = rowByQuest,
            width = (maxDepth - 1) * (config.nodeWidth + config.horizontalSpacing) + config.nodeWidth + 2 * config.margin,
            height = math.max(1, maxRow + 1) * (config.nodeHeight + config.verticalSpacing) - config.verticalSpacing + 2 * config.margin,
            tree = tree,
        }
    end

    local function getZoneLayoutContext(zoneID)
        local anchor = { type = "zone", zoneID = zoneID }
        local filters = {
            showLocked = showLockedQuests,
            showUnderLevel = showUnderLevelQuests,
            showRestricted = showRestrictedQuests,
        }
        local graphVersionKey = getGraphVersionKey()
        local graph = getGlobalGraph(graphVersionKey)
        local extractionKey = getExtractionCacheKey(graphVersionKey, anchor, filters)
        local subgraph = extractionCache[extractionKey]
        if not subgraph then
            local zoneQuests = graph.questIDsByZone[zoneID]
            local completedSet = buildCompletedSet(zoneQuests or {})
            subgraph = extract(anchor, graph, completedSet, filters)
            extractionCache[extractionKey] = subgraph
        end

        local layoutData = layoutCache[extractionKey]
        if not layoutData then
            layoutData = layout(subgraph, addon.Config)
            layoutCache[extractionKey] = layoutData
        end

        return {
            subgraph = subgraph,
            layout = layoutData,
        }
    end

    local function buildZoneLayoutRefactored(zoneID)
        local context = getZoneLayoutContext(zoneID)
        local subgraph = context.subgraph
        local layoutData = context.layout
        local recommendationsSummary = subgraph.emptyMessage and "Next: no pending quests in this filtered view" or nil
        return {
            tree = layoutData.tree,
            width = layoutData.width,
            height = layoutData.height,
            zoneName = subgraph.zoneName,
            emptyMessage = subgraph.emptyMessage,
            shownQuestCount = subgraph.shownQuestCount,
            totalQuestCount = subgraph.totalQuestCount,
            recommendationsSummary = recommendationsSummary,
        }, context
    end

    buildZoneLayout = function(zoneID)
        local layoutData, context = buildZoneLayoutRefactored(zoneID)
        lastZoneLayoutContext = context
        return layoutData
    end

    local function paintNode(node, quest, state, reason, id)
        node.quest, node.state, node.reason = quest, state, reason
        local color = addon.Config.colors[state]
        local emphasis = node.isCriticalPath and 1 or 0.6
        local textAlpha = node.isCriticalPath and 1 or 0.75
        node.title:SetText(quest and quest.name or ("Quest " .. id))
        local recommendationRank = recommendationRankByQuestID[id]
        local chainStep = (node.step and node.totalSteps) and ("  Step " .. node.step .. "/" .. node.totalSteps) or ""
        if recommendationRank and recommendationRank <= 3 then
            if chainStep ~= "" then
                chainStep = chainStep .. " - #" .. recommendationRank
            else
                chainStep = "  #" .. recommendationRank
            end
        end
        node.info:SetText(addon.FormatQuestInfo(quest, id) .. chainStep)
        local blockerSummary = addon.GetQuestBlockerSummary(db, id, quest, state, reason)
        if blockerSummary and blockerSummary ~= "" then
            node.status:SetText(addon.Config.labels[state] .. " - " .. blockerSummary)
        else
            node.status:SetText(addon.Config.labels[state])
        end
        node.title:SetTextColor(color[1], color[2], color[3], textAlpha)
        node.info:SetTextColor(0.9, 0.9, 0.9, textAlpha)
        node.status:SetTextColor(color[1], color[2], color[3], textAlpha)
        if state == "completed" then
            node.background:SetColorTexture(0.12, 0.28, 0.15, 0.95 * emphasis)
        else
            node.background:SetColorTexture(0.08, 0.08, 0.08, 0.95 * emphasis)
        end
        for _, texture in ipairs(node.border) do
            texture:SetColorTexture(color[1], color[2], color[3], 1)
            texture:SetAlpha(emphasis)
        end
        for _, texture in ipairs(node.dashes) do texture:SetAlpha(emphasis) end
        if state == "active" then node.glow:Show() else node.glow:Hide() end
        setVisible(node.border, state ~= "underlevel" and state ~= "restricted")
        setVisible(node.dashes, state == "underlevel" or state == "restricted")
        local lockAlpha = state == "locked" and 0.7 or 1
        node.button:SetAlpha(emphasis * lockAlpha)
        if node.restrictionIcon then
            if state == "restricted" then
                node.restrictionIcon:SetColorTexture(addon.Config.colors.restricted[1], addon.Config.colors.restricted[2], addon.Config.colors.restricted[3], 1)
                node.restrictionIcon:Show()
            else
                node.restrictionIcon:Hide()
            end
        end
        if state == "active" or state == "underlevel" then
            animatedNodes[id] = node
        else
            animatedNodes[id] = nil
            for _, texture in ipairs(node.border) do
                texture:SetAlpha(emphasis)
            end
            for _, texture in ipairs(node.dashes) do
                texture:SetAlpha(emphasis)
            end
            node.glow:SetAlpha(1)
        end
    end

    local function formatPrereqList(prereqs, absoluteIDs)
        if type(prereqs) ~= "table" or not next(prereqs) then
            return "none"
        end
        local parts = {}
        for _, preQuestID in ipairs(prereqs) do
            -- QuestieDB treats preQuestGroup negatives specially; preQuestSingle values are used as-is.
            local resolvedID = absoluteIDs and math.abs(preQuestID) or preQuestID
            local preQuest = db.GetQuest(resolvedID)
            local name = preQuest and preQuest.name or ("Quest " .. resolvedID)
            parts[#parts + 1] = name .. " (" .. resolvedID .. ")"
            if #parts >= 5 then
                break
            end
        end
        if #parts < #prereqs then
            parts[#parts + 1] = "+" .. (#prereqs - #parts) .. " more"
        end
        return table.concat(parts, ", ")
    end

    local function getQuestRewardSummary(quest, compact)
        if type(quest) ~= "table" then
            return nil
        end
        local parts = {}
        if type(quest.experience) == "number" and quest.experience > 0 then
            parts[#parts + 1] = "XP " .. tostring(quest.experience)
        end
        if type(quest.reputationReward) == "table" and next(quest.reputationReward) then
            local totalRep = 0
            for _, repPair in ipairs(quest.reputationReward) do
                -- Questie commonly stores reputationReward entries as { factionID, value, ... }.
                -- We intentionally read index 2 and ignore other trailing metadata.
                local value = type(repPair) == "table" and repPair[2] or nil
                if type(value) == "number" and value > 0 then
                    totalRep = totalRep + value
                end
            end
            if totalRep > 0 then
                parts[#parts + 1] = "Rep +" .. tostring(totalRep)
            end
        end
        if #parts == 0 then
            return nil
        end
        if compact and #parts > 1 then
            return parts[1]
        end
        return table.concat(parts, ", ")
    end

    local function getQuestRewardScore(quest)
        if type(quest) ~= "table" then
            return 0
        end
        local score = 0
        if type(quest.experience) == "number" and quest.experience > 0 then
            score = score + quest.experience
        end
        if type(quest.reputationReward) == "table" and next(quest.reputationReward) then
            for _, repPair in ipairs(quest.reputationReward) do
                -- Keep reward score parsing consistent with getQuestRewardSummary().
                local value = type(repPair) == "table" and repPair[2] or nil
                if type(value) == "number" and value > 0 then
                    score = score + (value * 0.5)
                end
            end
        end
        return score
    end

    showNodeTooltip = function(button, node, questID)
        if not GameTooltip then
            return
        end
        GameTooltip:SetOwner(button, "ANCHOR_RIGHT")
        local name = node.quest and node.quest.name or ("Quest " .. questID)
        GameTooltip:SetText(name .. " (" .. questID .. ")", 1, 1, 1)
        GameTooltip:AddLine("State: " .. addon.Config.labels[node.state], 0.85, 0.85, 0.85)
        if node.step and node.totalSteps then
            GameTooltip:AddLine("Chain step: " .. node.step .. "/" .. node.totalSteps, 0.85, 0.85, 0.85)
        end
        if node.quest then
            GameTooltip:AddLine("Prereq ANY: " .. formatPrereqList(node.quest.preQuestSingle, false), 0.85, 0.85, 0.85, true)
            GameTooltip:AddLine("Prereq ALL: " .. formatPrereqList(node.quest.preQuestGroup, true), 0.85, 0.85, 0.85, true)
            local rewardSummary = getQuestRewardSummary(node.quest, false)
            if rewardSummary then
                GameTooltip:AddLine("Rewards: " .. rewardSummary, 0.75, 0.9, 0.75)
            end
        end
        if node.reason and node.reason ~= "" then
            GameTooltip:AddLine(node.reason, 1, 0.82, 0.35, true)
        end
        if node.state == "restricted" then
            local restrictedColor = addon.Config.colors.restricted
            GameTooltip:AddLine("Restricted: " .. (node.restrictionDetail or "race/class requirement not met"),
                restrictedColor[1], restrictedColor[2], restrictedColor[3], true)
        end
        GameTooltip:Show()
    end

    local function refresh()
        -- Keep reason history across zone switches so repeated "reason changed" logs stay meaningful.
        local zoneContext = lastZoneLayoutContext
        if selectedZoneID then
            zoneContext = getZoneLayoutContext(selectedZoneID)
            lastZoneLayoutContext = zoneContext
        end
        local latestTree = zoneContext and zoneContext.layout and zoneContext.layout.tree or {}
        local criticalQuestSet = zoneContext and zoneContext.subgraph and zoneContext.subgraph.criticalQuestSet or {}
        local refreshedStatesByID = {}
        local rootStats = {}
        local recommendations = {}
        for id, node in pairs(nodes) do
            local layoutNode = latestTree[id]
            if layoutNode then
                node.step = layoutNode.step
                node.totalSteps = layoutNode.totalSteps
                node.chainLength = layoutNode.chainLength
                node.rootID = layoutNode.rootID
                node.rootRank = layoutNode.rootRank
                node.rootName = layoutNode.rootName
            end
            local quest, state, reason, eligibility = addon.GetQuestState(db, id)
            refreshedStatesByID[id] = { quest = quest, state = state, reason = reason, eligibility = eligibility }
            if reason and reportedReasons[id] ~= reason then
                addon.Log("Quest " .. id .. ": " .. reason)
            end
            reportedReasons[id] = reason
            if state == "restricted" then
                node.restrictionDetail = (eligibility and eligibility.detail) or reason
            else
                node.restrictionDetail = nil
            end

            local rootID = node.rootID or id
            local stats = rootStats[rootID]
            if not stats then
                stats = {
                    name = node.rootName or (node.quest and node.quest.name) or ("Quest " .. rootID),
                    rank = node.rootRank or 999999,
                    total = 0,
                    completed = 0,
                }
                rootStats[rootID] = stats
            end
            stats.total = stats.total + 1
            if state == "completed" then
                stats.completed = stats.completed + 1
            else
                local priority
                if state == "active" then
                    priority = 0
                elseif state == "available" then
                    priority = 1
                elseif state == "underlevel" then
                    priority = 2
                elseif state == "restricted" then
                    priority = 3
                elseif state == "locked" then
                    priority = 4
                else
                    priority = 5
                end
                recommendations[#recommendations + 1] = {
                    id = id,
                    name = (quest and quest.name) or ("Quest " .. id),
                    state = state,
                    priority = priority,
                    rootRank = node.rootRank or 999999,
                    step = node.step or 1,
                    totalSteps = node.totalSteps or 1,
                    blocker = addon.GetQuestBlockerSummary(db, id, quest, state, reason),
                    rewardSummary = getQuestRewardSummary(quest, true),
                    rewardScore = getQuestRewardScore(quest),
                }
            end
        end
        for id, node in pairs(nodes) do
            node.isCriticalPath = criticalQuestSet[id] and true or false
        end

        table.sort(recommendations, function(left, right)
            if left.priority ~= right.priority then
                return left.priority < right.priority
            end
            if left.rootRank ~= right.rootRank then
                return left.rootRank < right.rootRank
            end
            if left.step ~= right.step then
                return left.step < right.step
            end
            if left.name ~= right.name then
                return left.name < right.name
            end
            return left.id < right.id
        end)
        activeRecommendations = recommendations
        recommendationRankByQuestID = {}
        for rank, item in ipairs(activeRecommendations) do
            recommendationRankByQuestID[item.id] = rank
        end
        if recommendationCursor > #activeRecommendations then
            recommendationCursor = 0
        end

        local orderedRoots = {}
        for rootID, stats in pairs(rootStats) do
            orderedRoots[#orderedRoots + 1] = { id = rootID, stats = stats }
        end
        table.sort(orderedRoots, function(left, right)
            if left.stats.rank ~= right.stats.rank then
                return left.stats.rank < right.stats.rank
            end
            if left.stats.name ~= right.stats.name then
                return left.stats.name < right.stats.name
            end
            return left.id < right.id
        end)
        local chainProgressParts = {}
        for _, item in ipairs(orderedRoots) do
            local stats = item.stats
            chainProgressParts[#chainProgressParts + 1] = stats.name .. " " .. stats.completed .. "/" .. stats.total
            if #chainProgressParts >= 3 then
                break
            end
        end
        if #chainProgressParts > 0 then
            chainProgressTextFull = "Chains: " .. table.concat(chainProgressParts, "  |  ")
        else
            chainProgressTextFull = "Chains: none"
        end

        local recommendationParts = {}
        for index, item in ipairs(activeRecommendations) do
            if index > 3 then
                break
            end
            local blocker = item.blocker and item.blocker ~= "" and (" - " .. item.blocker) or ""
            recommendationParts[#recommendationParts + 1] = item.name .. " (" .. item.step .. "/" .. item.totalSteps .. blocker .. ")"
        end
        if #recommendationParts > 0 then
            recommendationsTextFull = "Next: " .. table.concat(recommendationParts, "  |  ")
        else
            recommendationsTextFull = "Next: no pending quests in this filtered view"
        end
        local rewardCandidates = {}
        for _, item in ipairs(activeRecommendations) do
            if item.rewardSummary and item.rewardSummary ~= "" and (item.rewardScore or 0) > 0 then
                rewardCandidates[#rewardCandidates + 1] = item
            end
        end
        table.sort(rewardCandidates, function(left, right)
            if left.rewardScore ~= right.rewardScore then
                return left.rewardScore > right.rewardScore
            end
            return left.id < right.id
        end)
        if #rewardCandidates > 0 then
            local rewardParts = {}
            for index, item in ipairs(rewardCandidates) do
                if index > 3 then
                    break
                end
                rewardParts[#rewardParts + 1] = item.name .. " (" .. item.rewardSummary .. ")"
            end
            if #rewardParts > 0 then
                recommendationsTextFull = recommendationsTextFull .. "  ||  Rewards: " .. table.concat(rewardParts, "  |  ")
            end
        end
        applyHeaderTexts()
        updateMiniPanelContent()

        for id, node in pairs(nodes) do
            local data = refreshedStatesByID[id]
            paintNode(node, data.quest, data.state, data.reason, id)
        end
        updateCanvasAnimationScript()

        for _, connection in ipairs(connections) do
            if connection.line then
                local parentNode = nodes[connection.parentID]
                local childNode = nodes[connection.childID]
                if parentNode and childNode then
                    local state = childNode.state
                    local parentCritical = parentNode.isCriticalPath
                    local childCritical = childNode.isCriticalPath
                    local alpha = (parentCritical and childCritical) and 0.95 or 0.35
                    if state == "locked" then
                        connection.line:SetColorTexture(0.45, 0.1, 0.1, alpha)
                    else
                        connection.line:SetColorTexture(0.7, 0.7, 0.7, alpha)
                    end
                else
                    connection.line:Hide()
                end
            end
        end
    end

    local function safeRefresh()
        local ok, err = xpcall(refresh, function(message) return tostring(message) end)
        if not ok then
            for id, node in pairs(nodes) do
                paintNode(node, nil, "unknown", "Tree refresh failed; see /qt log.", id)
            end
            updateCanvasAnimationScript()
            for _, connection in ipairs(connections) do
                if connection.line then
                    connection.line:SetColorTexture(0.7, 0.7, 0.7, 1)
                end
            end
            if err ~= lastError then
                addon.Log("Tree refresh failed: " .. err)
                addon.RecordError("tree-refresh", err)
                addon.Notify("Tree refresh failed: " .. err .. " See /qt log.")
                geterrorhandler()(err)
                lastError = err
            end
        else
            if lastError then addon.Log("Tree refresh recovered.") end
            lastError = nil
        end
    end

    local function buildTree(zoneID)
        poolGeneration = poolGeneration + 1
        local layout = buildZoneLayout(zoneID)
        clearTree()
        local activeNodeIDs = {}
        local activeLineKeys = {}
        activeRecommendations = {}
        recommendationRankByQuestID = {}
        recommendationCursor = 0
        headingTextFull = layout.zoneName .. "  |  Mouse wheel: scroll; Shift + wheel: horizontal"
        questCountTextFull = "Showing " .. (layout.shownQuestCount or 0) .. " / "
            .. (layout.totalQuestCount or 0) .. " quests"
        chainProgressTextFull = "Chains: none"
        recommendationsTextFull = layout.recommendationsSummary or "Next: no pending quests in this filtered view"
        applyHeaderTexts()
        canvasWidth = layout.width
        canvasHeight = layout.height
        canvas:SetSize(canvasWidth, canvasHeight)
        horizontal:SetValue(0)
        vertical:SetValue(0)
        if layout.emptyMessage then
            trimPools(activeNodeIDs, activeLineKeys)
            updateMiniPanelContent()
            updateScroll()
            addon.Log("Built zone layout: " .. layout.zoneName .. " (empty after filters)")
            return
        end

        local tree = layout.tree
        for id, data in pairs(tree) do
            activeNodeIDs[id] = true
            local node = acquireNode(id)
            local button = node.button
            button:ClearAllPoints()
            button:SetPoint("TOPLEFT", canvas, "TOPLEFT",
                addon.Config.margin + data.x * (addon.Config.nodeWidth + addon.Config.horizontalSpacing),
                -addon.Config.margin + data.y * (addon.Config.nodeHeight + addon.Config.verticalSpacing))

            nodes[id] = node
            node.title:SetText("Quest " .. id)
            local chainStep = (data.step and data.totalSteps) and ("  Step " .. data.step .. "/" .. data.totalSteps) or ""
            node.info:SetText(addon.FormatQuestInfo(nil, id) .. chainStep)
            node.status:SetText(addon.Config.labels.unknown)
            node.background:SetColorTexture(0.08, 0.08, 0.08, 0.95)
            node.step = data.step
            node.totalSteps = data.totalSteps
            node.chainLength = data.chainLength
            node.gridX = data.x
            node.gridRow = -data.y
            node.rootID = data.rootID
            node.rootRank = data.rootRank
            node.rootName = data.rootName
            node.isCriticalPath = data.isCriticalPath and true or false
            node.button:SetScript("OnUpdate", nil)
            node.button:Show()
        end
        if selectedQuestID and nodes[selectedQuestID] and nodes[selectedQuestID].selectionGlow then
            nodes[selectedQuestID].selectionGlow:Show()
        else
            selectedQuestID = nil
            for _, pooledNode in pairs(nodePoolByQuestID) do
                if pooledNode.selectionGlow then
                    pooledNode.selectionGlow:Hide()
                end
            end
        end

        for id, data in pairs(tree) do
            local sortedChildren = {}
            for _, childID in ipairs(data.next) do
                sortedChildren[#sortedChildren + 1] = childID
            end
            table.sort(sortedChildren, function(leftID, rightID)
                local leftNode = nodes[leftID]
                local rightNode = nodes[rightID]
                if leftNode and rightNode then
                    if (leftNode.gridX or 0) ~= (rightNode.gridX or 0) then
                        return (leftNode.gridX or 0) < (rightNode.gridX or 0)
                    end
                    if (leftNode.gridRow or 0) ~= (rightNode.gridRow or 0) then
                        return (leftNode.gridRow or 0) < (rightNode.gridRow or 0)
                    end
                end
                return leftID < rightID
            end)
            for _, childID in ipairs(sortedChildren) do
                if nodes[id] and nodes[childID] then
                    local connection = acquireConnection(id, childID)
                    if connection and connection.line then
                        activeLineKeys[getConnectionKey(id, childID)] = true
                        connection.line:Show()
                        connection.line:SetStartPoint("RIGHT", nodes[id].button, "RIGHT", 0, 0)
                        connection.line:SetEndPoint("LEFT", nodes[childID].button, "LEFT", 0, 0)
                        connections[#connections + 1] = connection
                    end
                end
            end
        end
        if (not canvas.CreateLine) and (not lineSupportLogged) then
            addon.Log("Connection lines are unavailable in this client; showing nodes only.")
            lineSupportLogged = true
        end

        trimPools(activeNodeIDs, activeLineKeys)
        updateScroll()
        addon.Log("Built zone layout: " .. layout.zoneName)
    end

    local function focusQuestNode(questID)
        local node = nodes[questID]
        if not node or not node.button then
            return false
        end

        local viewportWidth = scroll:GetWidth() or 1
        local viewportHeight = scroll:GetHeight() or 1
        local fullWidth = canvasWidth or 1
        local fullHeight = canvasHeight or 1

        local maxHorizontal = math.max(0, fullWidth - viewportWidth)
        local maxVertical = math.max(0, fullHeight - viewportHeight)
        local centerX = addon.Config.margin + (node.gridX or 0) * (addon.Config.nodeWidth + addon.Config.horizontalSpacing) + addon.Config.nodeWidth / 2
        local centerY = addon.Config.margin + (node.gridRow or 0) * (addon.Config.nodeHeight + addon.Config.verticalSpacing) + addon.Config.nodeHeight / 2
        local horizontalTarget = math.max(0, math.min(maxHorizontal, centerX - viewportWidth / 2))
        local verticalTarget = math.max(0, math.min(maxVertical, centerY - viewportHeight / 2))

        horizontal:SetValue(horizontalTarget)
        vertical:SetValue(verticalTarget)
        return true
    end

    local function findQuestInVisibleTree(query)
        local trimmed = tostring(query or ""):match("^%s*(.-)%s*$")
        if trimmed == "" then
            return nil
        end

        local id = tonumber(trimmed)
        if id then
            id = math.floor(id)
            if nodes[id] then
                return id
            end
        end

        local loweredQuery = string.lower(trimmed)
        local recommendationRank = {}
        for rank, item in ipairs(activeRecommendations or {}) do
            recommendationRank[item.id] = rank
        end

        local matches = {}
        for questID, node in pairs(nodes) do
            local name = node.quest and node.quest.name
            if name then
                local loweredName = string.lower(name)
                if loweredName == loweredQuery then
                    return questID
                end
                if string.find(loweredName, loweredQuery, 1, true) then
                    matches[#matches + 1] = {
                        id = questID,
                        name = loweredName,
                        isCriticalPath = node.isCriticalPath and true or false,
                        recommendationRank = recommendationRank[questID] or 999999,
                        step = node.step or 999999,
                    }
                end
            end
        end
        if #matches == 0 then
            return nil
        end
        table.sort(matches, function(left, right)
            if left.isCriticalPath ~= right.isCriticalPath then
                return left.isCriticalPath
            end
            if left.recommendationRank ~= right.recommendationRank then
                return left.recommendationRank < right.recommendationRank
            end
            if left.step ~= right.step then
                return left.step < right.step
            end
            if left.name ~= right.name then
                return left.name < right.name
            end
            return left.id < right.id
        end)
        return matches[1].id
    end

    local function findAndFocusQuest(query)
        local questID = findQuestInVisibleTree(query)
        if not questID then
            addon.Notify("No matching quest in current tree for: " .. tostring(query))
            return false
        end
        if not focusQuestNode(questID) then
            addon.Notify("Quest " .. questID .. " is not visible in current tree.")
            return false
        end
        if nodes[questID] and nodes[questID].button and nodes[questID].button.Click then
            nodes[questID].button:Click()
        end
        return true
    end

    local function refreshVisibleTree(rebuildLayout)
        if not selectedZoneID then
            return
        end
        if rebuildLayout then
            extractionCache = {}
            layoutCache = {}
            lastZoneLayoutContext = nil
            buildTree(selectedZoneID)
        end
        safeRefresh()
    end

    local function applyZoneSelection(zoneID, fromUser)
        if not zoneQuestMap[zoneID] then
            return
        end
        local zoneChanged = (selectedZoneID ~= zoneID)
        selectedZoneID = zoneID
        if fromUser then
            userSelectedZone = true
        end
        if zoneChanged then
            stateGeneration = stateGeneration + 1
            extractionCache = {}
            layoutCache = {}
            lastZoneLayoutContext = nil
        end
        if zoneDropdown and UIDropDownMenu_SetText then
            UIDropDownMenu_SetText(zoneDropdown, zoneNames[zoneID] or ("Zone " .. zoneID))
        elseif zoneSelectorLabel then
            zoneSelectorLabel:SetText(zoneNames[zoneID] or ("Zone " .. zoneID))
        end
        local ok, err = xpcall(function()
            buildTree(zoneID)
            safeRefresh()
        end, function(message) return tostring(message) end)
        if not ok then
            addon.Log("Tree layout failed: " .. err)
            addon.RecordError("zone-selection", err)
            addon.Notify("Tree layout failed: " .. err .. " See /qt log.")
            geterrorhandler()(err)
        end
    end

    local function chooseDefaultZone()
        local currentZoneID = addon.GetCurrentZoneId(zones, player)
        if currentZoneID and zoneQuestMap[currentZoneID] then
            return currentZoneID
        end
        return sortedZoneIDs[1]
    end

    local function refreshZoneCatalog()
        buildZoneCatalog()
        if not selectedZoneID or not zoneQuestMap[selectedZoneID] then
            selectedZoneID = chooseDefaultZone()
        end
        if zoneDropdown and UIDropDownMenu_SetText and selectedZoneID then
            UIDropDownMenu_SetText(zoneDropdown, zoneNames[selectedZoneID] or ("Zone " .. selectedZoneID))
        end
    end

    if UIDropDownMenu_Initialize and UIDropDownMenu_CreateInfo and UIDropDownMenu_SetText then
        zoneFilterBox = CreateFrame("EditBox", nil, controlsPanel, "InputBoxTemplate")
        zoneFilterBox:SetAutoFocus(false)
        zoneFilterBox:SetSize(170, 20)
        zoneFilterBox:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", 12, -12)
        zoneFilterBox:SetTextInsets(6, 6, 0, 0)
        zoneFilterBox:SetMaxLetters(60)
        zoneFilterBox:SetText("")
        zoneFilterBox:SetScript("OnTextChanged", function(self)
            rebuildFilteredZoneIDs()
            if UIDropDownMenu_Refresh then
                UIDropDownMenu_Refresh(zoneDropdown)
            end
            if UIDropDownMenu_CloseDropDownMenus then
                UIDropDownMenu_CloseDropDownMenus()
            elseif CloseDropDownMenus then
                CloseDropDownMenus()
            end
            if self.GetTextColor then
                if getZoneFilterQuery() ~= "" and #filteredZoneIDs == 0 then
                    self:SetTextColor(1, 0.4, 0.4)
                else
                    self:SetTextColor(1, 1, 1)
                end
            end
        end)
        zoneFilterBox:SetScript("OnEnterPressed", function(self)
            self:ClearFocus()
        end)
        zoneFilterBox:SetScript("OnEscapePressed", function(self)
            self:SetText("")
            self:ClearFocus()
        end)

        zoneDropdown = CreateFrame("Frame", "QuestTreeZoneDropdown", controlsPanel, "UIDropDownMenuTemplate")
        zoneDropdown:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", -8, -32)
        if UIDropDownMenu_SetWidth then UIDropDownMenu_SetWidth(zoneDropdown, 220) end
        if UIDropDownMenu_JustifyText then UIDropDownMenu_JustifyText(zoneDropdown, "LEFT") end
        local function addZoneEntry(zoneID, level)
            local info = UIDropDownMenu_CreateInfo()
            info.text = zoneNames[zoneID]
            info.checked = (zoneID == selectedZoneID)
            info.func = function()
                applyZoneSelection(zoneID, true)
                if zoneFilterBox then
                    zoneFilterBox:SetText("")
                    zoneFilterBox:ClearFocus()
                end
                if CloseDropDownMenus then CloseDropDownMenus() end
            end
            UIDropDownMenu_AddButton(info, level)
        end
        UIDropDownMenu_Initialize(zoneDropdown, function(_, level, menuList)
            level = level or 1
            if level == 1 then
                local query = getZoneFilterQuery()
                if query ~= "" then
                    if #filteredZoneIDs == 0 then
                        local emptyInfo = UIDropDownMenu_CreateInfo()
                        emptyInfo.text = "No matching zones"
                        emptyInfo.disabled = true
                        UIDropDownMenu_AddButton(emptyInfo, level)
                        return
                    end
                    for _, zoneID in ipairs(filteredZoneIDs) do
                        addZoneEntry(zoneID, level)
                    end
                    return
                end
                if #sortedContinentKeys == 0 then
                    for _, zoneID in ipairs(sortedZoneIDs) do
                        addZoneEntry(zoneID, level)
                    end
                    return
                end
                for _, continentKey in ipairs(sortedContinentKeys) do
                    local info = UIDropDownMenu_CreateInfo()
                    info.text = continentKey
                    info.hasArrow = true
                    info.notCheckable = true
                    info.value = continentKey
                    info.menuList = continentKey
                    UIDropDownMenu_AddButton(info, level)
                end
                return
            end
            if level == 2 then
                local effectiveMenuList = menuList
                if effectiveMenuList == nil and type(UIDROPDOWNMENU_MENU_VALUE) ~= "nil" then
                    effectiveMenuList = UIDROPDOWNMENU_MENU_VALUE
                end
                local zoneIDs = continentZonesByKey[effectiveMenuList] or {}
                if #zoneIDs == 0 then
                    local emptyInfo = UIDropDownMenu_CreateInfo()
                    emptyInfo.text = "No matching zones"
                    emptyInfo.disabled = true
                    UIDropDownMenu_AddButton(emptyInfo, level)
                    return
                end
                for _, zoneID in ipairs(zoneIDs) do
                    addZoneEntry(zoneID, level)
                end
            end
        end)
    else
        zoneSelectorLabel = controlsPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        zoneSelectorLabel:SetPoint("TOPLEFT", controlsPanel, "TOPLEFT", 12, -12)
        zoneSelectorLabel:SetPoint("TOPRIGHT", controlsPanel, "TOPLEFT", 268, -12)
        zoneSelectorLabel:SetJustifyH("LEFT")
        addon.Log("Dropdown API unavailable; zone cannot be changed in this client build.")
    end

    setControlsCollapsed(false)

    local initialized, initErr = xpcall(function()
        refreshZoneCatalog()
        applyZoneSelection(selectedZoneID, false)
    end, function(message) return tostring(message) end)
    if not initialized then
        local err = "Questie data is still loading: " .. tostring(initErr)
        addon.Log(err)
        addon.RecordError("initial-zone-catalog", err)
        headingTextFull = "Waiting for Questie data..."
        questCountTextFull = ""
        chainProgressTextFull = ""
        recommendationsTextFull = ""
        applyHeaderTexts()
        addon.Notify("Waiting for Questie data. Click Refresh in a few seconds if the tree is empty.")
    end

    addon.State.frame = panel
    addon.State.miniFrame = miniPanel
    addon.State.InvalidateQuestTreeGraph = function()
        graphCacheByVersion = {}
        extractionCache = {}
        layoutCache = {}
        lastZoneLayoutContext = nil
    end
    addon.State.ShowMiniPanel = function()
        updateMiniPanelContent()
        panel:Hide()
        miniPanel:Show()
    end
    addon.State.HideMiniPanel = function()
        miniPanel:Hide()
    end
    addon.State.FindAndFocusQuest = function(query)
        if not panel:IsShown() then
            panel:Show()
        end
        return findAndFocusQuest(query)
    end
    addon.State.CycleRecommendation = function()
        if not panel:IsShown() then
            panel:Show()
        end
        if not activeRecommendations or #activeRecommendations == 0 then
            addon.Notify("No recommended quests in this view.")
            return
        end
        recommendationCursor = recommendationCursor + 1
        if recommendationCursor > #activeRecommendations then
            recommendationCursor = 1
        end
        local recommendation = activeRecommendations[recommendationCursor]
        if not recommendation then
            addon.Notify("Recommendation list is unavailable. Click Refresh.")
            return
        end
        local now = type(GetTime) == "function" and GetTime() or 0
        if recommendation.id == lastRecommendationTriggerID
            and now > 0
            and (now - lastRecommendationTriggerAt) < 0.75 then
            return
        end
        lastRecommendationTriggerID = recommendation.id
        if now > 0 then
            lastRecommendationTriggerAt = now
        end
        local focused = focusQuestNode(recommendation.id)
        if nodes[recommendation.id] and nodes[recommendation.id].button and nodes[recommendation.id].button.Click then
            nodes[recommendation.id].button:Click()
        else
            addon.Notify("Recommendation " .. recommendation.name .. " is not visible in the current tree.")
        end
        if focused then
            addon.Log("Focused recommended quest: " .. recommendation.name .. " (ID " .. recommendation.id .. ")")
        end
    end

    local function handleZoneChangedIfAutomatic()
        if userSelectedZone then return end
        local currentZoneID = addon.GetCurrentZoneId(zones, player)
        if currentZoneID and zoneQuestMap[currentZoneID] and currentZoneID ~= selectedZoneID then
            applyZoneSelection(currentZoneID, false)
        end
    end

    local function scheduleStateRefresh()
        if stateRefreshPending then
            return
        end
        if not C_Timer or not C_Timer.After then
            if panel:IsShown() or (miniPanel and miniPanel:IsShown()) then
                refreshVisibleTree(false)
            end
            return
        end
        stateRefreshPending = true
        C_Timer.After(0.3, function()
            stateRefreshPending = false
            if panel:IsShown() or (miniPanel and miniPanel:IsShown()) then
                refreshVisibleTree(false)
            end
        end)
    end

    refreshButton:SetScript("OnClick", function()
        local ok, err = xpcall(function()
            refreshZoneCatalog()
            if selectedZoneID and zoneQuestMap[selectedZoneID] then
                refreshVisibleTree(true)
            else
                selectedZoneID = chooseDefaultZone()
                refreshVisibleTree(true)
            end
        end, function(message) return tostring(message) end)
        if not ok then
            addon.Log("Tree refresh failed: " .. err)
            addon.RecordError("refresh-button", err)
            addon.Notify("Tree refresh failed: " .. err .. " See /qt log.")
            geterrorhandler()(err)
        end
    end)
    jumpButton:SetScript("OnClick", function()
        local query = searchBox:GetText()
        if not query or query:match("^%s*$") then
            addon.Notify("Enter a quest ID or name, then click Jump.")
            return
        end
        findAndFocusQuest(query)
    end)
    searchBox:SetScript("OnEnterPressed", function(self)
        local query = self:GetText()
        if not query or query:match("^%s*$") then
            addon.Notify("Enter a quest ID or name, then press Enter.")
            return
        end
        findAndFocusQuest(query)
        self:ClearFocus()
    end)
    searchBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)

    local function applyFiltersFromUI()
        showLockedQuests = lockedFilter:GetChecked() and true or false
        showUnderLevelQuests = underLevelFilter:GetChecked() and true or false
        showRestrictedQuests = restrictedFilter and restrictedFilter:GetChecked() and true or false
        extractionCache = {}
        layoutCache = {}
        lastZoneLayoutContext = nil
        if selectedZoneID then
            applyZoneSelection(selectedZoneID, false)
        end
    end
    lockedFilter:SetScript("OnClick", applyFiltersFromUI)
    underLevelFilter:SetScript("OnClick", applyFiltersFromUI)
    if restrictedFilter then
        restrictedFilter:SetScript("OnClick", applyFiltersFromUI)
    end

    panel:SetScript("OnShow", function()
        if miniPanel and miniPanel:IsShown() then
            miniPanel:Hide()
        end
        applyHeaderTexts()
        if not userSelectedZone then
            local defaultZoneID = chooseDefaultZone()
            if defaultZoneID ~= selectedZoneID then
                applyZoneSelection(defaultZoneID, false)
                return
            end
        end
        stateGeneration = stateGeneration + 1
        extractionCache = {}
        layoutCache = {}
        lastZoneLayoutContext = nil
        safeRefresh()
    end)

    panel:RegisterEvent("QUEST_LOG_UPDATE")
    panel:RegisterEvent("QUEST_TURNED_IN")
    panel:RegisterEvent("PLAYER_LEVEL_UP")
    panel:RegisterEvent("PLAYER_ENTERING_WORLD")
    panel:RegisterEvent("ZONE_CHANGED_NEW_AREA")
    panel:SetScript("OnEvent", function(_, event)
        if event == "ZONE_CHANGED_NEW_AREA" then
            handleZoneChangedIfAutomatic()
            if panel:IsShown() or (miniPanel and miniPanel:IsShown()) then
                refreshVisibleTree(true)
            end
            return
        end
        if event == "PLAYER_ENTERING_WORLD" then
            local ok, err = xpcall(refreshZoneCatalog, function(message) return tostring(message) end)
            if not ok then
                addon.Log("Zone catalog refresh failed: " .. err)
                addon.RecordError("zone-catalog", err)
                geterrorhandler()(err)
            elseif (not selectedZoneID) and #sortedZoneIDs > 0 then
                applyZoneSelection(chooseDefaultZone(), false)
            end
            handleZoneChangedIfAutomatic()
        end
        if panel:IsShown() then
            if event == "PLAYER_LEVEL_UP" and C_Timer and C_Timer.After then
                stateGeneration = stateGeneration + 1
                extractionCache = {}
                layoutCache = {}
                C_Timer.After(0, function() refreshVisibleTree(false) end)
            elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" then
                stateGeneration = stateGeneration + 1
                extractionCache = {}
                layoutCache = {}
                scheduleStateRefresh()
            else
                safeRefresh()
            end
        elseif miniPanel and miniPanel:IsShown() then
            if event == "PLAYER_LEVEL_UP" and C_Timer and C_Timer.After then
                stateGeneration = stateGeneration + 1
                extractionCache = {}
                layoutCache = {}
                C_Timer.After(0, function() refreshVisibleTree(false) end)
            elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" then
                stateGeneration = stateGeneration + 1
                extractionCache = {}
                layoutCache = {}
                scheduleStateRefresh()
            else
                updateMiniPanelContent()
            end
        end
    end)

    addon.Log("Panel ready.")
end

function addon.HandleSlash(message)
    local trimmed = tostring(message or ""):match("^%s*(.-)%s*$")
    local command = ""
    local argument = ""
    if trimmed ~= "" then
        command, argument = trimmed:match("^(%S+)%s*(.-)$")
        command = command and command:lower() or ""
        argument = argument or ""
    end
    if command == "log" then
        addon.Notify("Recent QuestTree log entries:")
        for _, entry in ipairs(QuestTreeLog) do print(entry) end
    elseif command == "mini" then
        if type(addon.State.ShowMiniPanel) == "function" then
            addon.State.ShowMiniPanel()
        else
            addon.Notify("Mini panel is not ready yet.")
        end
    elseif command == "debug" then
        if type(QuestTreeDebugSnapshot) ~= "table" or not QuestTreeDebugSnapshot.lastError then
            addon.Notify("No recorded QuestTree debug error yet in this UI load.")
            return
        end
        addon.Notify("Last error: [" .. (QuestTreeDebugSnapshot.lastScope or "?") .. "] "
            .. tostring(QuestTreeDebugSnapshot.lastError))
        if QuestTreeDebugSnapshot.lastTime then
            print("QuestTree last error time: " .. QuestTreeDebugSnapshot.lastTime)
        end
        if QuestTreeDebugSnapshot.lastStack then
            print("QuestTree last stack: " .. QuestTreeDebugSnapshot.lastStack)
        end
    elseif command == "next" then
        if type(addon.State.CycleRecommendation) ~= "function" then
            addon.Notify("Recommendations are not ready yet.")
            return
        end
        addon.State.CycleRecommendation()
    elseif command == "find" then
        if argument == "" then
            addon.Notify("Usage: /qt find <quest id or name>")
            return
        end
        if type(addon.State.FindAndFocusQuest) ~= "function" then
            addon.Notify("Search is not ready yet.")
            return
        end
        addon.State.FindAndFocusQuest(argument)
    elseif command ~= "" then
        addon.Notify("Usage: /qt, /qt mini, /qt next, /qt find <quest>, /qt log, or /qt debug")
    elseif not addon.State.frame then
        addon.Log("Cannot open panel: initialization failed.")
        addon.Notify("Panel initialization failed. Type /qt log for details.")
    elseif addon.State.frame:IsShown() then
        addon.State.frame:Hide()
        addon.Log("Panel closed.")
    else
        if addon.State.miniFrame and addon.State.miniFrame:IsShown() then
            addon.State.miniFrame:Hide()
        end
        addon.State.frame:Show()
        addon.Log("Panel opened.")
    end
end
