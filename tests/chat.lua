-- SPDX-License-Identifier: GPL-3.0-or-later
-- Strict small mock of the modern callback argument order and normal
-- ChatEdit activation. It proves boundary logic, not actual game behavior.
dofile("Forever/Engine.lua")
dofile("Forever/Syllables.lua")
dofile("Forever/StaticWeights.lua")
for _, name in ipairs({"Base","Wow","Daily","Letter"}) do dofile("Dict/Pinyin/Pinyin_"..name.."_Dict.lua") end
dofile("Forever/Composer.lua")
local count=0
local function expect(condition,label)
    count=count+1
    if not condition then error("FAIL: "..label,2) end
end
local objects, events, notices={}, {}, {}
local methods={}
local noop=function() end
for _,key in ipairs({"SetSize","SetFrameStrata","SetAllPoints","SetColorTexture","SetPoint","SetJustifyH","ClearAllPoints","SetWidth","SetTextColor"}) do methods[key]=noop end
methods.Show=function(s) s.shown=true end
methods.SetShown=function(s,value) s.shown=value end
methods.Hide=function(s) s.shown=false end
methods.SetScript=function(s,k,func) s.scripts[k]=func end
methods.HookScript=function(s,k,func)
    s.hooks[k]=s.hooks[k] or {}; table.insert(s.hooks[k],func)
end
methods.Fire=function(s,k,...)
    if s.scripts[k] then s.scripts[k](s,...) end
    for _,func in ipairs(s.hooks[k] or {}) do func(s,...) end
end
methods.RegisterEvent=function(s,k) s.registered[k]=true; events[s]=true end
methods.UnregisterEvent=function(s,k) s.registered[k]=nil end
methods.IsObjectType=function(s,k) return s.kind==k end
methods.GetParent=function(s) return s.parent end
methods.IsVisible=function(s) return s.shown~=false and (not s.parent or s.parent.shown~=false) end
methods.GetWidth=function(s) return s.width or 1920 end
methods.GetHeight=function(s) return s.height or 1080 end
methods.GetLeft=function(s) return s.left or 1000 end
methods.GetRight=function(s) return s.right or 1600 end
methods.GetTop=function(s) return s.top or 800 end
methods.GetBottom=function(s) return s.bottom or 300 end
methods.GetEffectiveScale=function() return 1 end
methods.HasFocus=function(s) return s.focus==true end
methods.GetText=function(s) return s.value or "" end
methods.GetCursorPosition=function(s) return s.cursor or 0 end
methods.SetCursorPosition=function(s,pos) s.cursor=pos end
methods.GetMaxBytes=function(s) return s.maxBytes or 255 end
methods.GetMaxLetters=function(s) return s.maxLetters or 255 end
methods.SetText=function(s,value)
    s.value=value; s.cursor=#value
    if s.kind=="EditBox" then s.writes=(s.writes or 0)+1; s:Fire("OnTextChanged",false) end
end
methods.Manual=function(s,suffix)
    s.value=s:GetText()..suffix; s.cursor=#s.value; s:Fire("OnTextChanged",true)
end
methods.AddMessage=function(s,msg) notices[#notices+1]=msg end
local function object(kind,name)
    local s=setmetatable({kind=kind,scripts={},hooks={},registered={}}, {__index=methods})
    if name then _G[name]=s end
    table.insert(objects,s)
    return s
end
methods.CreateTexture=function() return object("Texture") end
methods.CreateFontString=function() return object("FontString") end
function CreateFrame(kind,name,parent) return object(kind,name) end
UIParent=object("Frame")
DEFAULT_CHAT_FRAME=object("Frame")
SlashCmdList={}
NUM_CHAT_WINDOWS=2
ChatFrame1EditBox=object("EditBox"); ChatFrame1={editBox=ChatFrame1EditBox}
ChatFrame2EditBox=object("EditBox"); ChatFrame2={editBox=ChatFrame2EditBox}
LocalOtherEditBox=object("EditBox")
BankItemSearchBox=object("EditBox")
local nativeEnter=0
local function oldText(self,userInput) self.nativeTexts=(self.nativeTexts or 0)+1 end
local function oldEnter() nativeEnter=nativeEnter+1 end
for _,box in ipairs({ChatFrame1EditBox,ChatFrame2EditBox,LocalOtherEditBox}) do
    box:SetScript("OnTextChanged",oldText)
    box:SetScript("OnEnterPressed",oldEnter)
end
local active
local function gameActiveWindow() return active end
local function gameActivateChat(box)
    if active then active.focus=false; active:Fire("OnEditFocusLost") end
    active=box; active.focus=true; active:Fire("OnEditFocusGained")
end
if arg and arg[1]=="modern" then
    ChatFrameUtil={GetActiveWindow=gameActiveWindow,ActivateChat=gameActivateChat}
else
    ChatEdit_GetActiveWindow=gameActiveWindow
    ChatEdit_ActivateChat=gameActivateChat
end
function hooksecurefunc(scope,key,fn)
    if type(scope)=="string" then fn=key; key=scope; scope=_G end
    local old=scope[key]
    scope[key]=function(...) old(...); fn(...) end
end
local function activate(box)
    if ChatFrameUtil then ChatFrameUtil.ActivateChat(box) else ChatEdit_ActivateChat(box) end
end
local function fire(event,...)
    for obj in pairs(events) do if obj.registered[event] then obj:Fire("OnEvent",event,...) end end
end
local function createBag()
    ContainerFrameCombinedBags=object("Frame")
    ContainerFrame1=object("Frame")
    BagItemSearchBox=object("EditBox")
    BagItemSearchBox.parent=ContainerFrameCombinedBags
    BagItemSearchBox.maxLetters=15
    BagItemSearchBox.maxBytes=0
    BagItemSearchBox:SetScript("OnTextChanged",function(self,userInput)
        self.nativeTexts=(self.nativeTexts or 0)+1
        self.nativeFilter=self:GetText()
        -- Model Blizzard's own native search synchronization; plugin must
        -- not observe or hook this other non-allowed EditBox.
        if BankItemSearchBox:GetText()~=self:GetText() then BankItemSearchBox:SetText(self:GetText()) end
    end)
    BagItemSearchBox:SetScript("OnHide",function(self)
        self.nativeHide=true
        self:SetText("")
    end)
end
if not ChatFrameUtil then createBag() end
dofile("Forever/Chat.lua")
fire("ADDON_LOADED","WowCNInput")
fire("PLAYER_LOGIN")
if ChatFrameUtil then
    createBag()
    fire("ADDON_LOADED","Blizzard_UIPanels_Game")
end
expect(WowCNForeverSettings.enabled and WowCNForeverSettings.scheme=="ziranma","settings default")
local one, two=ChatFrame1EditBox, ChatFrame2EditBox
local function typeKeys(box,keys) for i=1,#keys do box:Manual(keys:sub(i,i)) end end
activate(one)
typeKeys(one,"nihk")
expect(one:GetText()=="nihk" and WowCNForeverCandidateFrame.shown,"manual candidate shown")
expect((one.writes or 0)==0,"no write until explicit selection")
typeKeys(one," ")
expect(one:GetText()=="你好" and one.writes==1 and not WowCNForeverCandidateFrame.shown,"explicit native space -> Chinese")
expect(one.scripts.OnTextChanged==oldText and one.scripts.OnEnterPressed==oldEnter,"native scripts unmodified")
one:Fire("OnEnterPressed")
expect(nativeEnter==1,"original Enter called exactly once")
expect(one.nativeTexts==6,"native text callbacks still intact")
one:SetText("")
typeKeys(one,"vsgo")
local first
for _, obj in ipairs(objects) do
    if obj.kind=="Button" and obj.shown then first=obj; break end
end
expect(first~=nil,"candidate button shown")
first:Fire("OnClick")
expect(one:GetText()=="中国","mouse candidate selection")
one:SetText("")
typeKeys(one,"ni")
activate(two)
expect(not WowCNForeverCandidateFrame.shown,"focus switch hides candidates")
typeKeys(two,"nihk1")
expect(two:GetText()=="你好" and one:GetText()=="ni","boxes remain isolated")
expect(LocalOtherEditBox.hooks.OnTextChanged==nil and LocalOtherEditBox.scripts.OnTextChanged==oldText,"non-chat box not hooked")
LocalOtherEditBox:Manual("nihk ")
expect(LocalOtherEditBox:GetText()=="nihk ","non-chat unchanged")
two:SetText("")
typeKeys(two,"/wi qp ")
expect(two:GetText()=="/wi qp ","slash command untouched")
SlashCmdList.WOWCNFOREVER("qp")
two:SetText("")
typeKeys(two,"nihao ")
expect(two:GetText()=="你好","runtime full pinyin command")
SlashCmdList.WOWCNFOREVER("en")
two:SetText("")
typeKeys(two,"nihao ")
expect(two:GetText()=="nihao ","English direct mode")
SlashCmdList.WOWCNFOREVER("sp")
two:SetText("")
two.maxBytes=5
typeKeys(two,"nihk ")
expect(two:GetText()=="nihk ","over-limit selection not written")
two.maxBytes=255
two:SetText("")
two:Manual("nihk")
expect(two:GetText()=="nihk" and not WowCNForeverCandidateFrame.shown,"paste-like event not selected")
expect(WowCNForeverSettings.scheme=="ziranma" and WowCNForeverSettings.enabled,"scheme persistence")
local temp=object("EditBox")
activate(temp)
typeKeys(temp,"nihk ")
expect(temp:GetText()=="你好","temporary chat activated by native API")
expect(two:GetText()=="nihk","temporary chat does not mutate prior chat")

-- Exact native combined bag search, not a generic EditBox or bank.
if active then active.focus=false; active:Fire("OnEditFocusLost"); active=nil end
local bag=BagItemSearchBox
bag.focus=true; bag:Fire("OnEditFocusGained")
typeKeys(bag,"moubuijx")
expect(bag:GetText()=="moubuijx" and WowCNForeverCandidateFrame.shown,"bag manual candidate shown")
expect((bag.writes or 0)==0 and bag.nativeFilter=="moubuijx","native search works while composing")
typeKeys(bag," ")
expect(bag:GetText()=="魔兽世界" and bag.nativeFilter=="魔兽世界","bag Chinese selected via native filter")
expect(BankItemSearchBox:GetText()=="魔兽世界" and not BankItemSearchBox.hooks.OnTextChanged,"only native synchronization; bank untouched by plugin")
bag:SetText("")
typeKeys(bag,"nihk")
bag.value="nih"; bag.cursor=3; bag:Fire("OnTextChanged",true)
typeKeys(bag,"k ")
expect(bag:GetText()=="你好" and bag.nativeFilter=="你好","bag backspace and select")
bag.value="n"; bag.cursor=1; bag:Fire("OnTextChanged",true)
typeKeys(bag,"ihk ")
expect(bag:GetText()=="你好","bag select-all replace query")
bag:SetText("")
typeKeys(bag,"ni")
bag.focus=false; bag:Fire("OnEditFocusLost")
expect(not WowCNForeverCandidateFrame.shown,"bag focus loss hides candidate")
bag.focus=true; bag:Fire("OnEditFocusGained")
bag.shown=false; bag:Fire("OnHide")
expect(bag.nativeHide and bag:GetText()=="" and bag.nativeFilter=="" and not WowCNForeverCandidateFrame.shown,"native hide/clear preserved")
bag.shown=true; bag:Fire("OnShow")
typeKeys(bag,"nihk ")
expect(bag:GetText()=="你好","bag reopen")
bag.focus=false; bag:Fire("OnEditFocusLost")
bag.parent=ContainerFrame1; bag:SetText("")
bag.focus=true; bag:Fire("OnEditFocusGained")
typeKeys(bag,"nihk ")
expect(bag:GetText()=="nihk ","same native frame in non-combined context passes through")
expect(LocalOtherEditBox.hooks.OnTextChanged==nil,"still no generic hook")
bag.focus=false; bag:Fire("OnEditFocusLost")
activate(one); one:SetText("")
typeKeys(one,"womfyiqiqudafubf ")
expect(one:GetText()=="我们一起去打副本" and not WowCNForeverCandidateFrame.shown,"chat whole sentence after bag")

for key in pairs(WowCNForeverSettings) do expect(key=="scheme" or key=="enabled","settings contains no user text") end
print(string.format("chat adapter (%s): %d assertions PASS",ChatFrameUtil and "ChatFrameUtil" or "ChatEdit",count))
