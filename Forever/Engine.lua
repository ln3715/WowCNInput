-- SPDX-License-Identifier: GPL-3.0-or-later
-- Pure-Lua, bounded dictionary lookup. No frame, chat, disk or network APIs.
WowCNForever = { dictionaries = {}, natural = {} }
local M = WowCNForever
M.MAX_CODE = 24
M.MAX_CANDIDATES = 100

-- v3 upstream dictionaries call this at load time. No user dictionary.
function WowCNDB_RegisterDict(name, data, metadata)
    M.dictionaries[name] = data
end

-- 自然码 (Ziranma); reference: rime/rime-double-pinyin double_pinyin.schema.yaml
-- GPLv3, see README. Mapping is expressed here as phonetic finals, not a
-- replacement dictionary. Valid syllables eliminate impossible combinations.
local finals = {
    a="a", o="o", e="e", i="i", u="u", v="v",
    iu="q", ia="w", ua="w", uan="r", van="r", ue="t", ve="t",
    ing="y", uai="y", uo="o", un="p", vn="p",
    iong="s", ong="s", iang="d", uang="d", en="f", eng="g",
    ang="h", ian="m", an="j", iao="c", ao="k", ai="l",
    ei="z", ie="x", ui="v", ou="b",
}
finals["in"] = "n"
local initials = { zh="v", ch="i", sh="u" }
local zero = {
    a={"aa"}, o={"oo"}, e={"ee"}, ai={"ai","al"}, an={"an","aj"},
    ao={"ao","ak"}, ang={"ah"}, ei={"ei","ez"}, en={"en","ef"},
    eng={"eg"}, er={"er"}, ou={"ou","ob"},
}
local priority = {"Pinyin_Base", "Pinyin_Wow", "Pinyin_Daily", "Pinyin_Letter"}
local function addMapping(code, syllable)
    if not code or #code ~= 2 then return end
    local group = M.natural[code]
    if not group then group = {}; M.natural[code] = group end
    for _, s in ipairs(group) do if s == syllable then return end end
    group[#group+1] = syllable
end

function M.init()
    if M.initialized then return end
    M.initialized = true
    for _, syllable in ipairs(M.syllables) do
        if zero[syllable] then
            for _, code in ipairs(zero[syllable]) do addMapping(code, syllable) end
        else
            local initial = syllable:sub(1,2)
            if not initials[initial] then initial = syllable:sub(1,1) end
            local final = syllable:sub(#initial + 1)
            local f = finals[final]
            if f then
                addMapping((initials[initial] or initial) .. f, syllable)
                -- Natural-code accepts both ju/jv, qu/qv, xu/xv, yu/yv.
                if final == "u" and initial:match("^[jqxy]$") then
                    addMapping(initial .. "v", syllable)
                end
            end
        end
    end
end

local function lookup(key, consume, out, seen)
    for _, name in ipairs(priority) do
        local dict = M.dictionaries[name]
        local words = dict and dict[key]
        if words then
            for _, word in ipairs(words) do
                if #out >= M.MAX_CANDIDATES then return end
                -- Text only: no UI escape/link or control sequences, no slash command.
                if type(word) == "string" and not word:find("[%c|]") and word:sub(1,1) ~= "/" and #word > 0 then
                    local dedup = word .. "\0" .. consume
                    if not seen[dedup] then
                        seen[dedup] = true
                        out[#out+1] = { text=word, consume=consume }
                    end
                end
            end
        end
    end
end

-- Decode one complete sequence of two-key syllables, bounded to 64 complete
-- branches even for ambiguous rare syllables. No dictionary scan per keystroke.
local function decode(code, consume, out, seen)
    local budget = 64
    local function visit(pos, key)
        if budget <= 0 or #out >= M.MAX_CANDIDATES then return end
        if pos > #code then
            budget = budget - 1
            lookup(key, consume, out, seen)
            return
        end
        local group = M.natural[code:sub(pos,pos+1)]
        if not group then return end
        for _, syllable in ipairs(group) do
            visit(pos+2, key .. syllable)
        end
    end
    -- An invalid pair means no path, so do not explore preceding ambiguity.
    for pos=1,#code,2 do if not M.natural[code:sub(pos,pos+1)] then return end end
    visit(1,"")
end

function M.candidates(code, scheme)
    if type(code) ~= "string" or #code == 0 or #code > M.MAX_CODE or not code:match("^[a-z]+$") then return {} end
    M.init()
    local out, seen = {}, {}
    if scheme == "quanpin" then
        -- Exact longest prefix first; selecting a shorter word keeps the tail.
        for len=#code,1,-1 do
            lookup(code:sub(1,len),len,out,seen)
            if #out >= M.MAX_CANDIDATES then break end
        end
    else
        -- Never consume an incomplete double-pinyin pair. Prefix matches let
        -- the user compose longer phrases a word at a time.
        for len=#code-(#code%2),2,-2 do
            decode(code:sub(1,len),len,out,seen)
            if #out >= M.MAX_CANDIDATES then break end
        end
    end
    return out
end
