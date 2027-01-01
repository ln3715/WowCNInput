-- SPDX-License-Identifier: GPL-3.0-or-later
-- Pure geometry. Inspired by mature IME panels: one horizontal candidate
-- row or a single vertical list, measured text and padding instead of a grid.
-- Fcitx5 Classic UI layout reference: https://fcitx-im.org/wiki/Fcitx_5_Theme
local M=WowCNForever
local PAD,GAP,ROW_GAP=8,6,3
local TEXT_PAD=4

function M.candidateLayout(entries,opts)
    -- All dimensions are in UIParent logical units. The caller measures the
    -- actual font, including wrapped line height. Never reduce the font.
    local measure=opts.measure
    local cap=math.max(1,math.floor(opts.maxWidth))
    local innerCap=math.max(1,cap-PAD*2)
    local items={}
    local naturalRow,maxItem,long=0,0,false
    for i,item in ipairs(entries) do
        local w,h=measure("candidate",item.label)
        w=math.ceil(w)
        items[i]={width=w,height=h}
        maxItem=math.max(maxItem,w+TEXT_PAD*2)
        naturalRow=naturalRow+w+TEXT_PAD*2+(i>1 and GAP or 0)
        if (item.sentence and item.chars>=8) or item.chars>12 then long=true end
    end
    local vertical=#items>0 and (long or naturalRow>innerCap)
    local mw,mh=measure("mode",opts.mode)
    local cw,ch=measure("code",opts.code)
    local pw,ph=measure("page",opts.page)
    local fw,fh=measure("help",opts.help)
    local ew,eh=measure("candidate",opts.empty)
    mw,pw=math.ceil(mw),math.ceil(pw)
    local headerNatural=mw+GAP+cw+GAP+pw
    local splitHeader=headerNatural>innerCap
    local headerNeed=splitHeader and math.max(mw+GAP+pw,cw) or headerNatural
    local candidateNeed=#items==0 and ew or (vertical and maxItem or naturalRow)
    local inner=math.min(innerCap,math.ceil(math.max(headerNeed,fw,candidateNeed)))
    local result={width=inner+PAD*2,vertical=vertical,cells={}}
    local y=PAD
    local headHeight=math.max(mh,ph)
    result.mode={x=PAD,y=y,w=math.min(mw,inner),h=headHeight}
    result.page={x=PAD+math.max(0,inner-pw),y=y,w=math.min(pw,inner),h=headHeight}
    if splitHeader then
        y=y+headHeight+ROW_GAP
        local _,height=measure("code",opts.code,inner)
        result.code={x=PAD,y=y,w=inner,h=height,wrap=true}
        y=y+height
    else
        local codeWidth=math.max(1,inner-mw-pw-GAP*2)
        local _,height=measure("code",opts.code,codeWidth)
        headHeight=math.max(headHeight,height)
        result.mode.h=headHeight
        result.page.h=headHeight
        result.code={x=PAD+mw+GAP,y=y,w=codeWidth,h=headHeight,wrap=false}
        y=y+headHeight
    end
    y=y+GAP
    if #items==0 then
        local _,height=measure("candidate",opts.empty,inner)
        result.empty={x=PAD,y=y,w=inner,h=height,wrap=true}
        y=y+height
    elseif vertical then
        for i,item in ipairs(entries) do
            local _,height=measure("candidate",item.label,math.max(1,inner-TEXT_PAD*2))
            local rowHeight=math.max(18,height+4)
            result.cells[i]={x=PAD,y=y,w=inner,h=rowHeight,wrap=true}
            y=y+rowHeight+(i<#items and ROW_GAP or 0)
        end
    else
        local x=PAD
        local rowHeight=18
        for _,item in ipairs(items) do rowHeight=math.max(rowHeight,item.height+4) end
        for i,item in ipairs(items) do
            local width=item.width+TEXT_PAD*2
            result.cells[i]={x=x,y=y,w=width,h=rowHeight,wrap=false}
            x=x+width+GAP
        end
        y=y+rowHeight
    end
    y=y+GAP
    local _,helpHeight=measure("help",opts.help,inner)
    result.help={x=PAD,y=y,w=inner,h=helpHeight,wrap=true}
    result.height=y+helpHeight+PAD
    return result
end
