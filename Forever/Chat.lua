-- SPDX-License-Identifier: GPL-3.0-or-later
-- Forever (Interface 16001) chat edit-box adapter.
-- No automatic chat sending, key injection, player APIs, or non-chat hooks.
local M = WowCNForever
local composer = M.Composer.new()
local attached = setmetatable({}, {__mode="k"})
local active
local busy=false

local panel=CreateFrame("Frame", "WowCNForeverCandidateFrame", UIParent)
panel:SetSize(460, 134)
panel:SetFrameStrata("TOOLTIP")
if panel.SetClampedToScreen then panel:SetClampedToScreen(true) end
panel:Hide()
local bg=panel:CreateTexture(nil,"BACKGROUND")
bg:SetAllPoints(panel)
bg:SetColorTexture(0.05,0.05,0.08,0.93)
local title=panel:CreateFontString(nil,"OVERLAY","GameFontNormal")
title:SetPoint("TOPLEFT",panel,"TOPLEFT",10,-8)
local help=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
help:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",10,8)
help:SetText("空格选首词  1–0选词  - / =翻页   /wi 切换")
local buttons={}

local function activeWindow()
    if type(ChatEdit_GetActiveWindow)=="function" then
        return ChatEdit_GetActiveWindow()
    end
    if ChatFrameUtil and type(ChatFrameUtil.GetActiveWindow)=="function" then
        return ChatFrameUtil.GetActiveWindow()
    end
end
local function isActive(box)
    return box and box==active and activeWindow()==box and box:HasFocus()
end
local function update()
    if not isActive(active) or not composer.prefix or #composer.candidates==0 then
        panel:Hide()
        return
    end
    panel:ClearAllPoints()
    -- Default above the lower chat area. Avoid repositioning chat itself.
    panel:SetPoint("BOTTOMLEFT",active,"TOPLEFT",0,4)
    title:SetText((composer.scheme=="quanpin" and "全拼" or "自然码").."  "..composer.code.."  "..composer.page.."/"..composer:pageCount())
    for i=1,10 do
        local candidate=composer.candidates[(composer.page-1)*10+i]
        local button=buttons[i]
        if candidate then
            button.text:SetText((i%10)..". "..candidate.text)
            button:Show()
        else button:Hide() end
    end
    panel:Show()
end

local function writeSelection(box,text)
    if not text or not isActive(box) then return false end
    -- Never truncate an existing message to force a candidate into a limit.
    if box.GetMaxBytes then
        local max=box:GetMaxBytes()
        if max and max>0 and #text>max then composer:begin(box:GetText()); update(); return false end
    end
    if box.GetMaxLetters then
        local max=box:GetMaxLetters()
        local chars=0
        for i=1,#text do local b=text:byte(i); if b<128 or b>=192 then chars=chars+1 end end
        if max and max>0 and chars>max then composer:begin(box:GetText()); update(); return false end
    end
    busy=true
    local ok=pcall(function() box:SetText(text); box:SetCursorPosition(#text) end)
    busy=false
    if not ok or box:GetText()~=text then composer:begin(box:GetText()) end
    update()
    return ok
end

for i=1,10 do
    local b=CreateFrame("Button",nil,panel)
    b:SetSize(218,15)
    local col=(i-1)%2
    local row=math.floor((i-1)/2)
    b:SetPoint("TOPLEFT",panel,"TOPLEFT",10+col*222,-28-row*15)
    b.text=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    b.text:SetAllPoints(b)
    b.text:SetJustifyH("LEFT")
    if b.text.SetWordWrap then b.text:SetWordWrap(false) end
    local idx=i
    b:SetScript("OnClick",function()
        if not isActive(active) or active:GetCursorPosition()~=#active:GetText() then return end
        writeSelection(active,composer:select(idx,active:GetText()))
    end)
    buttons[i]=b
end

local function focus(box)
    if activeWindow()~=box or not box:HasFocus() then return end
    active=box
    composer:begin(box:GetText())
    panel:Hide()
end
local function attach(box)
    if not box or attached[box] or not box.IsObjectType or not box:IsObjectType("EditBox") or not box.HookScript then return end
    attached[box]=true
    -- Only append hooks. Never replace Blizzard's edit-box callbacks or its
    -- Enter/Escape/chat parser. Enter is always controlled by the game/player.
    box:HookScript("OnEditFocusGained",focus)
    box:HookScript("OnEditFocusLost",function(self)
        if active==self then active=nil; composer:leave(); panel:Hide() end
    end)
    box:HookScript("OnTextChanged",function(self,userInput)
        if busy then return end
        if not isActive(self) then return end
        local text=self:GetText()
        local result=composer:change(text,self:GetCursorPosition(),userInput==true)
        if result then writeSelection(self,result) else update() end
    end)
    if activeWindow()==box and box:HasFocus() then focus(box) end
end

local function attachKnownChatBoxes()
    for i=1,(NUM_CHAT_WINDOWS or 10) do
        local frame=_G["ChatFrame"..i]
        attach((frame and frame.editBox) or _G["ChatFrame"..i.."EditBox"])
    end
    -- The game function itself returns the current chat input, not a generic
    -- focused EditBox. This also covers a temporary whisper chat frame.
    attach(activeWindow())
end
local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent",function(self,event)
    if event~="PLAYER_LOGIN" then return end
    self:UnregisterEvent("PLAYER_LOGIN")
    attachKnownChatBoxes()
    if type(hooksecurefunc)=="function" then
        if type(ChatEdit_ActivateChat)=="function" then
            hooksecurefunc("ChatEdit_ActivateChat",function()
                attachKnownChatBoxes()
                local box=activeWindow()
                if box and box~=active then focus(box) end
            end)
        elseif ChatFrameUtil and type(ChatFrameUtil.ActivateChat)=="function" then
            hooksecurefunc(ChatFrameUtil,"ActivateChat",function()
                attachKnownChatBoxes()
                local box=activeWindow()
                if box and box~=active then focus(box) end
            end)
        end
    end
end)

-- Only harmless scheme settings are persisted; user text/learning never is.
local function mode(enable,scheme)
    composer:mode(enable,scheme)
    WowCNForeverSettings={enabled=enable,scheme=composer.scheme}
    if isActive(active) then composer:begin(active:GetText()) end
    update()
end
events:RegisterEvent("ADDON_LOADED")
events:HookScript("OnEvent",function(self,event,addon)
    if event=="ADDON_LOADED" and addon=="WowCNInput" then
        local saved=type(WowCNForeverSettings)=="table" and WowCNForeverSettings or nil
        mode(not saved or saved.enabled~=false,saved and saved.scheme)
        self:UnregisterEvent("ADDON_LOADED")
    end
end)
local function announce()
    if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("WowCNInput："
        ..(composer.enabled and (composer.scheme=="quanpin" and "全拼" or "自然码双拼") or "英文直通")) end
end
function WowCNForever_Toggle()
    mode(not composer.enabled,composer.scheme)
    announce()
end
SLASH_WOWCNFOREVER1="/wi"
SLASH_WOWCNFOREVER2="/winput"
SlashCmdList["WOWCNFOREVER"]=function(msg)
    msg=(msg or ""):lower():match("^%s*(.-)%s*$")
    if msg=="ziranma" or msg=="sp" then mode(true,"ziranma"); announce()
    elseif msg=="quanpin" or msg=="qp" then mode(true,"quanpin"); announce()
    elseif msg=="en" or msg=="off" then mode(false,composer.scheme); announce()
    elseif msg=="" then WowCNForever_Toggle()
    elseif DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("/wi  /wi sp  /wi qp  /wi en") end
end
BINDING_HEADER_WOWCNINPUT="WowCNInput 中文输入"
BINDING_NAME_TOGGLEWOWCNINPUT="切换中文输入"
