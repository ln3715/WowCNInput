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
    return math.max(1, math.ceil(#self.candidates / 10))
end
function C:select(index, currentText, trigger)
    local candidate = self.candidates[(self.page-1)*10+index]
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
        local index = char==" " and 1 or (char:match("^%d$") and tonumber(char) or nil)
        if index==0 then index=10 end
        if index then
            local result = self:select(index,text,char)
            if result then return result end
        elseif char=="-" or char=="=" then
            local delta=char=="=" and 1 or -1
            self.page=math.max(1,math.min(self:pageCount(),self.page+delta))
            -- User deliberately paged; remove only this single paging key.
            self.previous=previous
            return previous
        end
    end
    self:clear()
    return nil
end
