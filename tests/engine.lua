-- SPDX-License-Identifier: GPL-3.0-or-later
dofile("Forever/Engine.lua")
dofile("Forever/Syllables.lua")
dofile("Forever/StaticWeights.lua")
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
expect(#M.candidates(string.rep("ni",33))==0,"input length bound")
expect(#M.candidates("ni")<=M.MAX_CANDIDATES,"candidate bound")
expect(has("nihkvsgo","你好",nil,4),"segmented phrase remains selectable")
expect(top("nihkvsgo").text=="你好中国","assembled whole sentence first")
expect(top("jntmwjuhyiqidafubf").text=="今天晚上一起打副本","long game sentence")
expect(top("womfyiqiqudafubf").text=="我们一起去打副本","different game sentence")
expect(top("mytmuhwuwomfzljm").text=="明天上午我们再见","ordinary long sentence")
expect(has("woxdmlyijmvdbz","我想买一件装备",nil,14),"homophone alternate candidate")
expect(top("mingtianshangwuwomenzaijian","quanpin").text=="明天上午我们再见","full-pinyin whole sentence")
expect(has("jntmwjuhyiqidafubf","今天",nil,4),"whole sentence keeps shorter prefix")
expect(has("womfyiqiqudafubfn","我们一起去打副本",nil,16),"odd pending key consumes only complete pairs")
expect(M.frequency.yiqi[1][2]>0 and type(M.frequency.yiqi[1][2])=="number","static explicit frequency")
local weights={}
for _, item in ipairs(M.frequency.yiqi) do weights[item[1]]=item[2] end
expect(weights["一起"]==500907 and weights["一期"]==12205,"verified public raw weights")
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
text=typeText(c,"前缀","nihkvsgo")
local chosen
for i,item in ipairs(c.candidates) do
    if item.text=="你好" and item.consume==4 then chosen=i; break end
end
expect(chosen~=nil,"prefix exists after sentence suggestions")
c.page=math.floor((chosen-1)/M.PAGE_SIZE)+1
text=c:select((chosen-1)%M.PAGE_SIZE+1,text)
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
expected=c.candidates[M.PAGE_SIZE+1].text
text=typeText(c,text,"1")
expect(text==expected,"second page selection")
c:begin("")
text=typeText(c,"","nihk")
text=c:change("nih",3,true) or "nih"
expect(text=="nih" and c.code=="nih","backspace")
text=typeText(c,text,"k")
expect(c:select(1,text)=="你好","explicit candidate click")
c:begin("")
text=typeText(c,"","jntmwjuhyiqidafubf ")
expect(text=="今天晚上一起打副本","whole sentence manual space selection")
c:begin("旧查询")
expect(c:change("n",1,true)==nil and c.prefix=="" and c.code=="n","manual select all and restart")
expect(typeText(c,"n","ihk ")=="你好","replace-all composition commits correctly")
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
-- Real user-reported code ceui now has four ordered pages (5+5+5+1);
-- the dictionary results are unchanged.
c:mode(true,"ziranma"); c:begin("")
text=typeText(c,"","ceui")
expect(M.PAGE_SIZE==5 and text=="ceui" and c:pageCount()==4 and #c.candidates==16,"ceui actual four pages")
expect(c.candidates[1].text=="测试" and c.candidates[6].text=="策是" and c.candidates[11].text=="测" and c.candidates[16].text=="恻","ceui true page boundaries")
expect(c:change("ceui+",4,true)=="ceui" and c.page==2,"plus with pre-update cursor")
expect(c:change("ceui",4,false)==nil and c.page==2 and c.prefix=="","duplicate programmatic notification keeps page")
expect(c:change("ceui=",5,true)=="ceui" and c.page==3,"third page")
expect(c:change("ceui=",5,true)=="ceui" and c.page==4,"fourth page")
expect(c:change("ceui+",5,true)=="ceui" and c.page==4,"upper boundary")
expect(c:change("ceui-",4,true)=="ceui" and c.page==3,"minus with pre-update cursor")
expect(c:change("ceui-",5,true)=="ceui" and c.page==2,"second page")
expect(c:change("ceui-",5,true)=="ceui" and c.page==1,"first page")
expect(c:change("ceui-",5,true)=="ceui" and c.page==1,"lower boundary")
expect(c:turnPages("+","ceui",4,true)=="ceui" and c.page==2,"confirmed char with native max-length no insertion")
expect(c:select(1,"ceui")=="策是","second page candidate still select-able")
c:begin("")
text=typeText(c,"","ceui")
expect(c:select(6,text)==nil and c.page==1 and c.code=="ceui","reject out-of-page direct selection")
expect(typeText(c,text,"5")=="册是","fifth candidate number works")
c:begin("")
expect(typeText(c,"","ceui6")=="ceui6" and not c.prefix,"six is ordinary input, not hidden candidate")
c:begin("")
expect(typeText(c,"","ceui0")=="ceui0" and not c.prefix,"zero is ordinary input")
c:begin("")
text=typeText(c,"","ni")
expect(c:pageCount()==5,"five page key")
expect(c:turnPages("++","ni++",3,false)=="ni" and c.page==3,"rapid physical paging sequence")
expect(c:turnPages("++","ni++",4,false)=="ni" and c.page==5,"last page sequence")
expect(c:turnPages("+","ni+",3,false)=="ni" and c.page==5,"last page clamped")
expect(c:turnPages("-","ni-",0,false)==nil and c.page==5,"cursor before prefix end not consumed")
c:begin("")
expect(typeText(c,"","-+=")=="-+=","noncomposition punctuation untouched")
c:begin("")
text=typeText(c,"","ceui")
expect(c:change("ce-ui",3,true)==nil and not c.prefix,"mid-string symbol not hijacked")
local start=os.clock()
for i=1,250 do
    M.candidates("nihkmoubuijx","ziranma")
    M.candidates("nihaoshijie","quanpin")
end
print(string.format("engine + composer: %d assertions PASS; 500 mixed lookups %.3fs",count,os.clock()-start))
local worst=0
local codes={"jntmwjuhyiqidafubf","womfyiqiqudafubf","mytmuhwuwomfzljm","woxdmlyijmvdbz",string.rep("ni",32)}
for _, code in ipairs(codes) do
    local t=os.clock()
    M.candidates(code,"ziranma")
    worst=math.max(worst,os.clock()-t)
end
print(string.format("long/worst-case natural lookup max %.3fms",worst*1000))
