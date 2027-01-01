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
panel:SetSize(240, 70)
panel:SetFrameStrata("TOOLTIP")
if panel.SetClampedToScreen then panel:SetClampedToScreen(true) end
panel:Hide()
local bg=panel:CreateTexture(nil,"BACKGROUND")
bg:SetAllPoints(panel)
bg:SetColorTexture(0.05,0.05,0.08,0.93)
local title=panel:CreateFontString(nil,"OVERLAY","GameFontNormal")
local pageLabel=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
local codeLine=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight")
local emptyLine=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
local help=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
local helpText="空格首选　1–5选词　- / = (+)翻页"
help:SetText(helpText)
local emptyText="继续输入，或切换英文直通"
emptyLine:SetText(emptyText)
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
local probes={
    mode=panel:CreateFontString(nil,"OVERLAY","GameFontNormal"),
    code=panel:CreateFontString(nil,"OVERLAY","GameFontHighlight"),
    candidate=panel:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall"),
}
probes.page=probes.candidate
probes.help=probes.candidate
for _,probe in pairs(probes) do probe:Hide() end
local function stripColor(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x",""):gsub("|r",""))
end
local function fontMetrics(kind,text,maxWidth)
    local probe=probes[kind]
    local plain=stripColor(text)
    local size=12
    if probe.GetFont then local _,actual=probe:GetFont(); if actual and actual>0 then size=actual end end
    local estimate=0
    for i=1,#plain do
        local b=plain:byte(i)
        if b<128 then estimate=estimate+(b==32 and size*0.36 or size*0.62)
        elseif b>=192 then estimate=estimate+size end
    end
    -- Unconstrained text first, then constrain only measurement of wrapped
    -- height. No text clipping or font scaling in the actual candidate UI.
    probe:SetWidth(0)
    if probe.SetWordWrap then probe:SetWordWrap(false) end
    probe:SetText(plain)
    local measured=probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth() or (probe.GetStringWidth and probe:GetStringWidth() or 0)
    local width=math.ceil(math.max(1,estimate,measured or 0))
    local naturalHeight=probe.GetStringHeight and probe:GetStringHeight() or 0
    local lineHeight=math.ceil(math.max(size+2,naturalHeight or 0))
    if not maxWidth then return width,lineHeight end
    local avail=math.max(1,maxWidth)
    if probe.SetWordWrap then probe:SetWordWrap(true) end
    if probe.SetNonSpaceWrap then probe:SetNonSpaceWrap(true) end
    probe:SetWidth(avail)
    local actualHeight=probe.GetStringHeight and probe:GetStringHeight() or 0
    local lines=width>avail and math.max(1,math.ceil(charCount(plain)/math.max(1,math.floor(avail/size)))) or 1
    return math.min(width,avail),math.ceil(math.max(lineHeight*lines,actualHeight or 0))
end
local function placeText(font,rect,justify)
    font:ClearAllPoints()
    font:SetPoint("TOPLEFT",panel,"TOPLEFT",rect.x,-rect.y)
    font:SetWidth(rect.w)
    if font.SetHeight then font:SetHeight(rect.h) end
    font:SetJustifyH(justify or "LEFT")
    if font.SetJustifyV then font:SetJustifyV("TOP") end
    if font.SetWordWrap then font:SetWordWrap(rect.wrap==true) end
    if font.SetNonSpaceWrap then font:SetNonSpaceWrap(rect.wrap==true) end
end
local function bounds(frame)
    local ratio=(frame.GetEffectiveScale and UIParent.GetEffectiveScale)
        and frame:GetEffectiveScale()/UIParent:GetEffectiveScale() or 1
    local left=frame.GetLeft and frame:GetLeft()
    local right=frame.GetRight and frame:GetRight()
    local top=frame.GetTop and frame:GetTop()
    local bottom=frame.GetBottom and frame:GetBottom()
    return left and left*ratio,right and right*ratio,top and top*ratio,bottom and bottom*ratio
end
local function screenSize()
    return (UIParent.GetWidth and UIParent:GetWidth()) or 1920,(UIParent.GetHeight and UIParent:GetHeight()) or 1080
end
local function availableWidth()
    local sw=screenSize()
    local width=math.min(700,sw-16)
    if attached[active]=="combined-bag" and _G.ContainerFrameCombinedBags then
        local left,right=bounds(_G.ContainerFrameCombinedBags)
        local side=math.max(left or 0,right and sw-right or 0)-12
        -- If a usable side exists, respect it when choosing horizontal vs
        -- vertical rather than letting a wide row cover the native search.
        if side>=150 then width=math.min(width,side) end
    end
    return math.max(1,width)
end
local function anchorPanel(width,height)
    panel:ClearAllPoints()
    local sw,sh=screenSize()
    if attached[active]=="combined-bag" then
        local bag=_G.ContainerFrameCombinedBags
        local left,right,top,bottom=bounds(bag)
        -- Prefer space beside the entire native bag. Fall back above/below the
        -- bag, then above/below the edit box itself, never anchored ON it.
        if left and left>=width+8 then
            panel:SetPoint("TOPRIGHT",bag,"TOPLEFT",-8,0); return
        elseif right and sw-right>=width+8 then
            panel:SetPoint("TOPLEFT",bag,"TOPRIGHT",8,0); return
        elseif top and sh-top>=height+8 then
            panel:SetPoint("BOTTOMLEFT",bag,"TOPLEFT",0,8); return
        elseif bottom and bottom>=height+8 then
            panel:SetPoint("TOPLEFT",bag,"BOTTOMLEFT",0,-8); return
        end
    end
    local _,_,top,bottom=bounds(active)
    if top and sh-top>=height+4 then
        panel:SetPoint("BOTTOMLEFT",active,"TOPLEFT",0,4)
    elseif bottom and bottom>=height+4 then
        panel:SetPoint("TOPLEFT",active,"BOTTOMLEFT",0,-4)
    elseif bottom and top and bottom>sh-top then
        panel:SetPoint("TOPLEFT",active,"BOTTOMLEFT",0,-4)
    else
        panel:SetPoint("BOTTOMLEFT",active,"TOPLEFT",0,4)
    end
end
local function update()
    if not isActive(active) or not composer.prefix or composer.code=="" then
        panel:Hide()
        return
    end
    local entries={}
    local matched=0
    for i=1,M.PAGE_SIZE do
        local candidate=composer.candidates[(composer.page-1)*M.PAGE_SIZE+i]
        if candidate then
            entries[#entries+1]={label=i..". "..candidate.text,chars=charCount(candidate.text),sentence=candidate.sentence}
            matched=math.max(matched,candidate.consume)
        end
    end
    local modeText=composer.scheme=="quanpin" and "全拼" or "自然码双拼"
    local pageText=#entries>0 and (composer.page.."/"..composer:pageCount()) or "0/0"
    local matchedCode=composer.code:sub(1,matched)
    local remaining=composer.code:sub(matched+1)
    local codeText="|cff66ddee"..formatted(matchedCode,composer.scheme).."|r"
        ..(#remaining>0 and (" |cffaaaaaa"..formatted(remaining,composer.scheme).."|r") or "")
    local layout=M.candidateLayout(entries,{
        mode=modeText,code=codeText,page=pageText,help=helpText,empty=emptyText,
        measure=fontMetrics,maxWidth=availableWidth(),
    })
    panel:SetSize(layout.width,layout.height)
    anchorPanel(layout.width,layout.height)
    title:SetText(modeText); placeText(title,layout.mode)
    codeLine:SetText(codeText); placeText(codeLine,layout.code)
    pageLabel:SetText(pageText); placeText(pageLabel,layout.page,"RIGHT")
    placeText(help,layout.help)
    if layout.empty then placeText(emptyLine,layout.empty); emptyLine:Show() else emptyLine:Hide() end
    for i=1,M.PAGE_SIZE do
        local cell=layout.cells[i]
        local button=buttons[i]
        if cell then
            button:ClearAllPoints()
            button:SetSize(cell.w,cell.h)
            button:SetPoint("TOPLEFT",panel,"TOPLEFT",cell.x,-cell.y)
            button.text:SetText(entries[i].label)
            if button.text.SetWordWrap then button.text:SetWordWrap(cell.wrap) end
            if button.text.SetNonSpaceWrap then button.text:SetNonSpaceWrap(cell.wrap) end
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

for i=1,M.PAGE_SIZE do
    local b=CreateFrame("Button",nil,panel)
    b:Hide()
    b.text=b:CreateFontString(nil,"OVERLAY","GameFontHighlightSmall")
    b.text:SetPoint("TOPLEFT",b,"TOPLEFT",4,-2)
    b.text:SetPoint("BOTTOMRIGHT",b,"BOTTOMRIGHT",-4,2)
    b.text:SetJustifyH("LEFT")
    if b.text.SetJustifyV then b.text:SetJustifyV("MIDDLE") end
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
