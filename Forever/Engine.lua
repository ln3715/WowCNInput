-- SPDX-License-Identifier: GPL-3.0-or-later
-- Pure-Lua, bounded dictionary lookup. No frame, chat, disk or network APIs.
WowCNForever = { dictionaries = {}, natural = {} }
local M = WowCNForever
M.MAX_CODE = 64
M.MAX_CANDIDATES = 100
M.PAGE_SIZE = 5 -- one ordered candidate row, or five ordered vertical rows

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

local function lookup(key, consume, out, seen, limit, noLetters)
    limit=limit or M.MAX_CANDIDATES
    local function add(word, rank, dictIndex, weight, lexical)
        if #out>=limit then return end
        -- Text only: no UI escape/link, control sequences, or slash command.
        if type(word)~="string" or word:find("[%c|]") or word:sub(1,1)=="/" or #word==0 then return end
        local dedup=word.."\0"..consume
        if seen[dedup] then return end
        seen[dedup]=true
        out[#out+1]={text=word,consume=consume,rank=rank,dictIndex=dictIndex,weight=weight,lexical=lexical}
    end
    -- This list's explicit integers come directly from fixed Rime-Ice base
    -- and 8105 files. Original dictionary entries with no frequency retain
    -- their upstream order rather than receiving fabricated statistics.
    for rank, item in ipairs((M.frequency and M.frequency[key]) or {}) do
        add(item[1],rank,1,item[2])
        if #out>=limit then return end
    end
    for rank, word in ipairs((M.lexical and M.lexical[key]) or {}) do
        add(word,rank,1,nil,true)
        if #out>=limit then return end
    end
    for dictIndex, name in ipairs(priority) do
        local dict=(not noLetters or name~="Pinyin_Letter") and M.dictionaries[name]
        local words=dict and dict[key]
        if words then
            for rank, word in ipairs(words) do
                add(word,rank,dictIndex)
                if #out>=limit then return end
            end
        end
    end
end

-- Decode one complete sequence of two-key syllables, bounded to 64 complete
-- branches even for ambiguous rare syllables. No dictionary scan per keystroke.
local function decode(code, consume, out, seen, limit, noLetters)
    local budget = 64
    local function visit(pos, key)
        if budget <= 0 or #out >= (limit or M.MAX_CANDIDATES) then return end
        if pos > #code then
            budget = budget - 1
            lookup(key, consume, out, seen, limit, noLetters)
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

-- Sentence composition borrows the upstream's complete-word and prefix
-- matching but adds bounded suffix dynamic programming. Explicit public
-- static word weights rank known terms; unweighted terms use lexical/order
-- penalties, not fabricated frequencies. No contextual language model.
-- Each edge is a real dictionary word, exact code, top 8 entries. Max 10 paths
-- per suffix, max 8 double-pinyin syllables or 24 full-pinyin keys per edge.
local WORD_CHOICES, BEAM = 8, 10
local function insertPath(best, path)
    for i, old in ipairs(best) do
        if old.text == path.text then
            if old.cost <= path.cost then return end
            table.remove(best,i)
            break
        end
    end
    local at=#best+1
    for i, old in ipairs(best) do
        if path.cost < old.cost then at=i; break end
    end
    if at>BEAM then return end
    table.insert(best,at,path)
    if #best>BEAM then table.remove(best) end
end

local function sentence(code, scheme, out, seen)
    local step=scheme=="quanpin" and 1 or 2
    local complete=#code-(#code%step)
    if complete<step*2 then return end
    local edgeMax=scheme=="quanpin" and 24 or 16
    local dp={}
    dp[complete+1]={{text="",cost=0,parts=0}}
    -- A single-letters dictionary is a shorthand convenience, not a valid
    -- syllable for composing full sentences. Exclude it on all DP edges.
    for pos=complete-step+1,1,-step do
        local best={}
        local maxLen=math.min(edgeMax,complete-pos+1)
        for len=maxLen-(maxLen%step),step,-step do
            local suffix=dp[pos+len]
            if suffix and #suffix>0 then
                local segment=code:sub(pos,pos+len-1)
                local words={}
                if scheme=="quanpin" then
                    lookup(segment,len,words,{},WORD_CHOICES,true)
                else
                    decode(segment,len,words,{},WORD_CHOICES,true)
                end
                for _, word in ipairs(words) do
                    for _, tail in ipairs(suffix) do
                        -- Negative-log weight from the declared static source,
                        -- plus explicit per-piece segmentation penalty. Unknown
                        -- words/lexical-only extension terms get a fixed heuristic
                        -- cost (NOT an assigned frequency).
                        local wordCost
                        if word.weight and word.weight>0 then
                            wordCost=math.log(1000000000)-math.log(word.weight)
                        elseif word.lexical then
                            wordCost=17+math.min(word.rank,30)*0.1
                        else
                            wordCost=20+math.min(word.rank,30)*0.15+(word.dictIndex-1)*0.2
                        end
                        local cost=6+wordCost+tail.cost
                        insertPath(best,{text=word.text..tail.text,cost=cost,parts=tail.parts+1})
                    end
                end
            end
        end
        dp[pos]=best
    end
    for _, path in ipairs(dp[1] or {}) do
        if path.parts>1 then
            local key=path.text.."\0"..complete
            if not seen[key] then
                seen[key]=true
                out[#out+1]={text=path.text,consume=complete,sentence=true}
                if #out>=M.MAX_CANDIDATES then return end
            end
        end
    end
end

function M.candidates(code, scheme)
    if type(code) ~= "string" or #code == 0 or #code > M.MAX_CODE or not code:match("^[a-z]+$") then return {} end
    M.init()
    local out, seen = {}, {}
    local step=scheme=="quanpin" and 1 or 2
    local complete=#code-(#code%step)
    if complete<step then return out end
    local function find(len, limit)
        if scheme=="quanpin" then
            lookup(code:sub(1,len),len,out,seen,limit)
        else
            decode(code:sub(1,len),len,out,seen,limit)
        end
    end
    -- An exact known phrase always wins. Otherwise show complete assembled
    -- candidates first, before shorter word-prefix options.
    find(complete)
    if #out<M.MAX_CANDIDATES then sentence(code,scheme,out,seen) end
    -- Keep the original continuous prefix-match candidates available.
    for len=complete-step,step,-step do
        find(len)
        if #out>=M.MAX_CANDIDATES then break end
    end
    return out
end
