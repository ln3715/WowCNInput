-- SPDX-License-Identifier: GPL-3.0-or-later
-- Forever (Interface 16001) manual chat and native combined-bag search adapter.
-- No automatic chat sending, key injection, inventory queries or player APIs.
-- Verified original frames: see Doc/FOREVER-UI-REFERENCES.md.
local M = WowCNForever
local composer = M.Composer.new()
local attached = setmetatable({}, {__mode="k"})
local active
local busy=false
local pendingPage, latePage

local panel=CreateFrame("Frame", "WowCNForeverCandidateFrame", UIParent)
panel:SetSize(500, 154)
panel:SetFrameStrata("TOOLTIP")
if panel.SetClampedToScreen then panel:SetClampedToScreen(true) end
panel:Hide()
local bg=panel:CreateTexture(nil,"BACKGROUND")
bg:SetAllPoints(panel)
bg:SetColorTexture(0.05,0.05,0.08,0.93)
local title=panel:CreateFontString(nil,"OVERLAY","GameFontNormal")
title:SetPoint("TOPLEFT",panel,"TOPLEFT",10,-8)
local pageLabel=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
pageLabel:SetPoint("TOPRIGHT",panel,"TOPRIGHT",-10,-10)
local codeLine=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
codeLine:SetPoint("TOPLEFT",panel,"TOPLEFT",10,-29)
local emptyLine=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
emptyLine:SetPoint("TOPLEFT",panel,"TOPLEFT",10,-52)
emptyLine:SetText("继续输入，或切换英文直通")
local help=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
help:SetPoint("BOTTOMLEFT",panel,"BOTTOMLEFT",10,8)
help:SetText("空格首选　1–0选词　- / = (+)翻页　退格修改")
local buttons={}

local function activeWindow()
    if type(ChatEdit_GetActiveWindow)=="function" then
        return ChatEdit_GetActiveWindow()
    end
    if ChatFrameUtil and type(ChatFrameUtil.GetActiveWindow)=="function" then
        return ChatFrameUtil.GetActiveWindow()
    end
end
local function eligible(box)
    if not box or not box:HasFocus() then return false end
    if attached[box]=="chat" then return activeWindow()==box end
    -- This is the SAME native EditBox that Blizzard reparents to the combined
    -- bag. No guessed names, generic focused EditBox, bank/auction/mail hooks.
    return attached[box]=="combined-bag"
        and box==_G.BagItemSearchBox
        and _G.ContainerFrameCombinedBags~=nil
        and box:GetParent()==_G.ContainerFrameCombinedBags
        and box:IsVisible()
end
local function isActive(box)
    return box and box==active and eligible(box)
end
local function charCount(text)
    local count=0
    for i=1,#text do local b=text:byte(i); if b<128 or b>=192 then count=count+1 end end
    return count
end
local function formatted(code, scheme)
    if scheme=="quanpin" then return code end
    local pieces={}
    for i=1,#code,2 do pieces[#pieces+1]=code:sub(i,i+1) end
    return table.concat(pieces," ")
end
local function anchorPanel(width,height)
    panel:ClearAllPoints()
    if attached[active]=="combined-bag" then
        -- Prefer the free space beside the ENTIRE native bag, not on its
        -- contents or search bar. Coordinates are normalized to UIParent.
        local bag=_G.ContainerFrameCombinedBags
        local ratio=(bag.GetEffectiveScale and UIParent.GetEffectiveScale)
            and bag:GetEffectiveScale()/UIParent:GetEffectiveScale() or 1
        local left=bag.GetLeft and bag:GetLeft()
        local right=bag.GetRight and bag:GetRight()
        local top=bag.GetTop and bag:GetTop()
        local bottom=bag.GetBottom and bag:GetBottom()
        local screenWidth=UIParent.GetWidth and UIParent:GetWidth()
        local screenHeight=UIParent.GetHeight and UIParent:GetHeight()
        if left and left*ratio>width+12 then
            panel:SetPoint("TOPRIGHT",bag,"TOPLEFT",-8,0)
        elseif right and screenWidth and screenWidth-right*ratio>width+12 then
            panel:SetPoint("TOPLEFT",bag,"TOPRIGHT",8,0)
        elseif top and screenHeight and screenHeight-top*ratio>height+12 then
            panel:SetPoint("BOTTOMLEFT",bag,"TOPLEFT",0,8)
        elseif bottom and bottom*ratio>height+12 then
            panel:SetPoint("TOPLEFT",bag,"BOTTOMLEFT",0,-8)
        else
            -- Small display fallback: above the search box, clamped on screen.
            panel:SetPoint("BOTTOMLEFT",active,"TOPLEFT",0,4)
        end
    else
        panel:SetPoint("BOTTOMLEFT",active,"TOPLEFT",0,4)
    end
end
local function update()
    if not isActive(active) or not composer.prefix or composer.code=="" then
        panel:Hide()
        return
    end
    local width=500
    local visible=0
    local longest=0
    local matched=0
    for i=1,10 do
        local candidate=composer.candidates[(composer.page-1)*10+i]
        if candidate then
            visible=visible+1
            longest=math.max(longest,charCount(candidate.text))
            matched=math.max(matched,candidate.consume)
        end
    end
    -- A long assembled sentence gets a full-width row rather than truncating
    -- at the old half-width candidate cells. Short word pages stay compact.
    local columns=longest>13 and 1 or 2
    width=math.min(700,math.max(500,longest*16+80,#formatted(composer.code,composer.scheme)*7+30))
    if UIParent.GetWidth then width=math.min(width,UIParent:GetWidth()-16) end
    width=math.max(200,width)
    local rows=math.max(1,math.ceil(visible/columns))
    local height=78+rows*20
    panel:SetSize(width,height)
    anchorPanel(width,height)
    title:SetText(composer.scheme=="quanpin" and "全拼" or "自然码双拼")
    pageLabel:SetText(visible>0 and (composer.page.."/"..composer:pageCount()) or "0/0")
    local matchedCode=composer.code:sub(1,matched)
    local remaining=composer.code:sub(matched+1)
    codeLine:SetText("|cff66ddee"..formatted(matchedCode,composer.scheme).."|r"
        ..(#remaining>0 and (" |cffaaaaaa"..formatted(remaining,composer.scheme).."|r") or ""))
    if codeLine.SetWidth then codeLine:SetWidth(width-20) end
    if emptyLine.SetShown then emptyLine:SetShown(visible==0)
    elseif visible==0 then emptyLine:Show() else emptyLine:Hide() end
    for i=1,10 do
        local candidate=composer.candidates[(composer.page-1)*10+i]
        local button=buttons[i]
        if candidate then
            local col=(i-1)%columns
            local row=math.floor((i-1)/columns)
            local cellWidth=(width-20)/columns
            button:ClearAllPoints()
            button:SetSize(cellWidth-4,20)
            button:SetPoint("TOPLEFT",panel,"TOPLEFT",10+col*cellWidth,-50-row*20)
            local label=(i%10)..". "..candidate.text
            button.text:SetText(label)
            if button.text.SetTextColor then
                if i==1 then button.text:SetTextColor(0.4,0.87,0.94) else button.text:SetTextColor(1,1,1) end
            end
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
        local chars=charCount(text)
        if max and max>0 and chars>max then composer:begin(box:GetText()); update(); return false end
    end
    busy=true
    local ok=pcall(function() box:SetText(text); box:SetCursorPosition(#text) end)
    busy=false
    if not ok or box:GetText()~=text then composer:begin(box:GetText()) end
    update()
    return ok
end

-- Coordinate native OnTextChanged and OnChar without replacing either script
-- or injecting/intercepting game keys. One user paging gesture: one page.
-- OnChar can run before or after text/cursor mutation. A next-frame fallback
-- handles an actual user TextChanged without OnChar and max-length OnChar.
local function clearPendingPages()
    pendingPage,latePage=nil,nil
end
local function finishPage(p)
    if pendingPage~=p then return false end
    pendingPage=nil
    if not isActive(p.box) or not composer:canPage() or composer.previous~=p.base then return false end
    local text=p.box:GetText()
    if not p.manual and not p.char then
        -- A programmatic SetText or paste never grants permission to strip
        -- a symbol or turn a page.
        if text~=p.base then composer:begin(text) end
        update()
        return false
    end
    local result=composer:turnPages(p.keys,text,p.box:GetCursorPosition(),p.char and #p.keys==1)
    if not result then
        if text~=p.base then composer:begin(text) end
        update()
        return false
    end
    if text~=result then writeSelection(p.box,result) else update() end
    -- Fallback may consume before a delayed OnChar. Ignore that one duplicate
    -- in the same frame; a subsequent actual text mutation still works.
    if p.manual and not p.char then
        local marker={box=p.box,base=result,key=p.keys:sub(-1)}
        latePage=marker
        if C_Timer and type(C_Timer.After)=="function" then
            C_Timer.After(0,function() if latePage==marker then latePage=nil end end)
        end
    end
    return true
end
local function holdPage(box,keys,manual,char)
    local p=pendingPage
    if p and p.box==box and p.base==composer.previous and p.keys==keys then
        p.manual=p.manual or manual
        p.char=p.char or char
    else
        p={box=box,base=composer.previous,keys=keys,manual=manual,char=char}
        pendingPage=p
        if C_Timer and type(C_Timer.After)=="function" then
            C_Timer.After(0,function() finishPage(p) end)
        end
    end
    -- Both events already seen (in either order) or OnChar sees the actual
    -- appended character: no need to wait for the fallback. If the char event
    -- precedes insertion, wait for TextChanged or max-length fallback.
    if p.char and box:GetText()==p.base..p.keys then finishPage(p)
    elseif not (C_Timer and type(C_Timer.After)=="function") and box:GetText()==p.base..p.keys then
        finishPage(p)
    end
end
local function onPagingTextChanged(box,text,userInput)
    if not composer:canPage() then clearPendingPages(); return false end
    local keys=composer:pageSuffix(text)
    local p=pendingPage
    if p and p.box==box and p.base==composer.previous then
        if keys==p.keys then
            holdPage(box,keys,userInput,false)
            return true
        end
        -- Several rapid physical paging keys before a no-OnChar fallback.
        -- Each extension must itself be a single genuine user edit; pasted
        -- multi-key suffixes or programmatic text are not commands.
        if p.manual and userInput and keys and #keys==#p.keys+1 and keys:sub(1,#p.keys)==p.keys then
            p.keys=keys
            p.char=false
            return true
        end
        if text==p.base then return true end
        -- If normal manual typing follows a pending page before the next
        -- frame, remove only the proven paging suffix; retain the new key
        -- and let normal composition process it once.
        local raw=p.base..p.keys
        local cursor=box:GetCursorPosition()
        if p.manual and userInput and #text==#raw+1 and text:sub(1,#raw)==raw
            and cursor>=#raw and cursor<=#text then
            pendingPage=nil
            local clean=composer:turnPages(p.keys,raw,#raw,false)
            if clean then
                clean=clean..text:sub(-1)
                local selected=composer:change(clean,#clean,true)
                writeSelection(box,selected or clean)
                return true
            end
        end
        pendingPage=nil
    end
    if keys and #keys==1 then
        holdPage(box,keys,userInput,false)
        return true
    end
    return text==composer.previous
end
local function onPagingChar(box,key)
    if busy or not isActive(box) or not composer:canPage() or not composer:isPageKey(key) then return end
    local base=composer.previous
    local text=box:GetText()
    if latePage and latePage.box==box and latePage.base==base and latePage.key==key and text==base then
        latePage=nil
        return
    end
    local p=pendingPage
    if p and p.box==box and p.base==base and p.keys:sub(-1)==key and text==base..p.keys then
        holdPage(box,p.keys,p.manual,true)
    elseif text==base or text==base..key then
        holdPage(box,key,false,true)
    end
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
    if not eligible(box) then return end
    active=box
    clearPendingPages()
    composer:begin(box:GetText())
    panel:Hide()
end
local function attach(box,kind)
    if not box or attached[box] or not box.IsObjectType or not box:IsObjectType("EditBox") or not box.HookScript then return end
    attached[box]=kind
    -- Only append hooks. Never replace Blizzard's edit-box callbacks or its
    -- Enter/Escape/chat parser. Enter is always controlled by the game/player.
    box:HookScript("OnEditFocusGained",focus)
    box:HookScript("OnEditFocusLost",function(self)
        if active==self then active=nil; clearPendingPages(); composer:leave(); panel:Hide() end
    end)
    if kind=="combined-bag" then
        -- Native BagSearch_OnHide clears its own search if appropriate. Our
        -- hook only discards transient IME state after that native handler.
        box:HookScript("OnHide",function(self)
            if active==self then active=nil; clearPendingPages(); composer:leave(); panel:Hide() end
        end)
        box:HookScript("OnShow",function(self)
            if eligible(self) then focus(self) end
        end)
    end
    box:HookScript("OnTextChanged",function(self,userInput)
        if busy then return end
        if not isActive(self) then
            if active==self then active=nil; clearPendingPages(); composer:leave(); panel:Hide() end
            return
        end
        local text=self:GetText()
        if onPagingTextChanged(self,text,userInput==true) then update(); return end
        local result=composer:change(text,self:GetCursorPosition(),userInput==true)
        if result then writeSelection(self,result) else update() end
    end)
    box:HookScript("OnChar",onPagingChar)
    if eligible(box) then focus(box) end
end

local function attachKnownChatBoxes()
    for i=1,(NUM_CHAT_WINDOWS or 10) do
        local frame=_G["ChatFrame"..i]
        attach((frame and frame.editBox) or _G["ChatFrame"..i.."EditBox"],"chat")
    end
    -- The game function itself returns the current chat input, not a generic
    -- focused EditBox. This also covers a temporary whisper chat frame.
    attach(activeWindow(),"chat")
end
local function attachBagSearch()
    -- Blizzard_UIPanels_Game owns this frame (Interface 16001).
    attach(_G.BagItemSearchBox,"combined-bag")
end
local events=CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGIN")
events:SetScript("OnEvent",function(self,event)
    if event~="PLAYER_LOGIN" then return end
    self:UnregisterEvent("PLAYER_LOGIN")
    attachKnownChatBoxes()
    attachBagSearch()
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
    clearPendingPages()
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
    elseif event=="ADDON_LOADED" and addon=="Blizzard_UIPanels_Game" then
        attachBagSearch()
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
