-- SPDX-License-Identifier: GPL-3.0-or-later
dofile("Forever/Engine.lua")
dofile("Forever/Syllables.lua")
for _, name in ipairs({"Base","Wow","Daily","Letter"}) do
    dofile("Dict/Pinyin/Pinyin_"..name.."_Dict.lua")
end
dofile("Forever/Composer.lua")
local M=WowCNForever
local count=0
local function expect(condition, label)
    count=count+1
    if not condition then error("FAIL: "..label,2) end
end
local function has(code,word,scheme,consume)
    for _, c in ipairs(M.candidates(code,scheme)) do
        if c.text==word and (not consume or c.consume==consume) then return true end
    end
    return false
end
local function top(code,scheme)
    return M.candidates(code,scheme)[1]
end
expect(top("nihk").text=="你好","Ziranma ni hao")
expect(top("vsgo").text=="中国","Ziranma zhong guo")
expect(has("moubuijx","魔兽世界",nil,8),"WoW dictionary and natural mapping")
expect(has("uijx","世界",nil,4),"shi jie")
expect(has("ai","爱"),"zero initial direct ai")
expect(has("al","爱"),"zero initial alternative al")
expect(has("ah","昂"),"zero initial ang")
expect(has("oo","哦"),"zero initial o")
expect(has("ee","饿"),"zero initial e")
expect(has("jv","句"),"natural jv alternative")
expect(has("ju","句"),"natural ju")
expect(has("lt","略"),"natural lv-e")
expect(has("nt","虐"),"natural nv-e")
expect(has("nihao","你好","quanpin",5),"full pinyin")
expect(#M.candidates("n")==0,"not consume incomplete pair")
expect(has("nih","你",nil,2),"consume only complete pair")
expect(#M.candidates("!@#")==0,"reject punctuation")
expect(#M.candidates(string.rep("ni",13))==0,"input length bound")
expect(#M.candidates("ni")<=M.MAX_CANDIDATES,"candidate bound")
expect(has("nihkvsgo","你好",nil,4),"segmented phrase first")
local function typeText(c,text,keys)
    for i=1,#keys do
        text=text..keys:sub(i,i)
        text=c:change(text,#text,true) or text
    end
    return text
end
local c=M.Composer.new(); c:begin("")
expect(c.scheme=="ziranma" and c.enabled,"default")
local text=typeText(c,"","nihk ")
expect(text=="你好","space selects first")
text=typeText(c,text,"vsgo1")
expect(text=="你好中国","number chooses candidate")
c:begin("前缀")
text=typeText(c,"前缀","nihkvsgo ")
expect(text=="前缀你好vsgo" and c.code=="vsgo","segmented tail retained")
text=typeText(c,text," ")
expect(text=="前缀你好中国","partial selection preserves prefix/tail")
c:begin("")
text=typeText(c,"","ni")
local expected=c.candidates[2].text
text=typeText(c,text,"2")
expect(text==expected,"digit 2")
c:begin("")
text=typeText(c,"","ni")
expect(c:pageCount()>1,"multi-page candidates")
text=typeText(c,text,"=")
expect(text=="ni" and c.page==2,"next page")
expected=c.candidates[11].text
text=typeText(c,text,"1")
expect(text==expected,"second page selection")
c:begin("")
text=typeText(c,"","nihk")
text=c:change("nih",3,true) or "nih"
expect(text=="nih" and c.code=="nih","backspace")
text=typeText(c,text,"k")
expect(c:select(1,text)=="你好","explicit candidate click")
c:begin("hello")
expect(c:change("hello nihk",10,true)==nil and not c.prefix,"paste passes through")
c:begin("abc")
expect(c:change("anbc",2,true)==nil and not c.prefix,"mid-line edit passes through")
c:begin("")
text=typeText(c,"","/wi sp ")
expect(text=="/wi sp " and not c.prefix,"slash commands unchanged")
c:begin("")
expect(c:change("n",1,false)==nil and not c.prefix,"programmatic native text not captured")
c:begin("")
text=typeText(c,"","nihk")
expect(c:change("nihoo",5,true)==nil and not c.prefix,"modified text cancels selection")
c:mode(false,"ziranma"); c:begin("")
expect(typeText(c,"","nihk ")=="nihk ","English pass-through")
c:mode(true,"quanpin"); c:begin("")
expect(typeText(c,"","nihao ")=="你好","full pinyin selected")
c:leave()
expect(c.previous==nil and not c.prefix,"focus loss erases transient text")
local start=os.clock()
for i=1,1000 do
    M.candidates("nihkmoubuijx","ziranma")
    M.candidates("nihaoshijie","quanpin")
end
print(string.format("engine + composer: %d assertions PASS; 2000 lookups %.3fs",count,os.clock()-start))
