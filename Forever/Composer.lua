-- SPDX-License-Identifier: GPL-3.0-or-later
-- Transient, pure-Lua composition state. The only output is replacement text
-- after an explicit candidate selection (space, digit, or click).
local M = WowCNForever
local C = {}
C.__index = C
M.Composer = C

function C.new()
    return setmetatable({scheme="ziranma", enabled=true, page=1, candidates={}}, C)
end
function C:clear()
    self.prefix, self.code = nil, ""
    self.page, self.candidates = 1, {}
end
function C:begin(text)
    self:clear()
    self.previous = text or ""
end
function C:leave()
    self:clear()
    self.previous = nil
end
function C:refresh()
    self.candidates = M.candidates(self.code, self.scheme)
    self.page=1
end
function C:mode(enabled, scheme)
    self.enabled=enabled
    self.scheme=scheme == "quanpin" and "quanpin" or "ziranma"
    self:clear()
end
function C:pageCount()
    return math.max(1, math.ceil(#self.candidates / M.PAGE_SIZE))
end
-- Paging keys are controls only while a real candidate composition exists.
-- "+" is the user's shifted "="; neither spelling changes the query.
local pageDelta={["-"]=-1,["="]=1,["+"]=1}
function C:isPageKey(key)
    return pageDelta[key]~=nil
end
function C:canPage()
    return self.enabled and self.prefix~=nil and self.code~=""
        and #self.candidates>0 and self.previous==self.prefix..self.code
        and self.previous:sub(1,1)~="/"
end
function C:pageSuffix(text)
    if not self:canPage() or type(text)~="string" then return nil end
    local base=self.previous
    if text:sub(1,#base)~=base then return nil end
    local suffix=text:sub(#base+1)
    if #suffix==0 or #suffix>8 then return nil end
    for i=1,#suffix do if not pageDelta[suffix:sub(i,i)] then return nil end end
    return suffix
end
function C:turnPages(keys,text,cursor,allowUninserted)
    if not self:canPage() or type(keys)~="string" or #keys==0 or #keys>8 then return nil end
    local base=self.previous
    -- The engine may run OnTextChanged before updating the native byte
    -- cursor. Exact suffix comparison proves no letter/prefix was touched.
    -- A confirmed OnChar may also arrive when native max length rejects
    -- insertion (then no text is modified).
    if text~=base..keys and not (allowUninserted and text==base) then return nil end
    if type(cursor)~="number" or cursor<#base or cursor>#text then return nil end
    for i=1,#keys do if not pageDelta[keys:sub(i,i)] then return nil end end
    for i=1,#keys do
        self.page=math.max(1,math.min(self:pageCount(),self.page+pageDelta[keys:sub(i,i)]))
    end
    return base
end
function C:select(index, currentText, trigger)
    if type(index)~="number" or index%1~=0 or index<1 or index>M.PAGE_SIZE then return nil end
    local candidate = self.candidates[(self.page-1)*M.PAGE_SIZE+index]
    if not self.prefix or not candidate then return nil end
    local expected = self.prefix .. self.code .. (trigger or "")
    if currentText ~= expected then self:begin(currentText); return nil end
    local tail=self.code:sub(candidate.consume+1)
    local result=self.prefix .. candidate.text .. tail
    self.prefix = self.prefix .. candidate.text
    self.code = tail
    self.previous=result
    if #tail>0 then self:refresh() else self:clear() end
    return result
end

function C:change(text, cursor, userInput)
    local previous = self.previous
    local paging=self:pageSuffix(text)
    if userInput and paging and #paging==1 then
        local result=self:turnPages(paging,text,cursor,false)
        if result then return result end
    end
    -- Native post-change notifications can repeat the restored text. They
    -- are not a new user edit and must not discard the current composition.
    if self:canPage() and text==previous then return nil end
    self.previous=text
    -- Only genuine manual, append-at-end allowed EditBox input. Programmatic text, paste,
    -- replacement of a selection, mid-string editing and slash commands pass
    -- through unchanged; no unsafe inference from their contents.
    if not self.enabled or not userInput or cursor ~= #text or previous==nil or text:sub(1,1)=="/" then
        self:clear(); return nil
    end
    if self.prefix and #text==#previous-1 and previous:sub(1,#text)==text
        and text:sub(1,#self.prefix)==self.prefix then
        self.code=text:sub(#self.prefix+1)
        if self.code=="" then self:clear() else self:refresh() end
        return nil
    end
    if #text~=#previous+1 or text:sub(1,#previous)~=previous then
        -- A native "select all, then type one fresh letter" gesture
        -- (especially in a bag search) starts a new composition. Pasted or
        -- mid-line text remains untouched and never auto-converts.
        if #text==1 and text:match("^[a-z]$") then
            self.prefix, self.code="",text
            self:refresh()
        else self:clear() end
        return nil
    end
    local char=text:sub(-1)
    if char:match("^[a-z]$") then
        if not self.prefix then self.prefix=previous; self.code="" end
        self.code=self.code..char
        if #self.code>M.MAX_CODE then self:clear() else self:refresh() end
        return nil
    end
    if self.prefix and #self.candidates > 0 then
        local index = char==" " and 1 or (char:match("^[1-5]$") and tonumber(char) or nil)
        if index then
            local result = self:select(index,text,char)
            if result then return result end
        end
    end
    self:clear()
    return nil
end
