# 无限服原生组合背包与候选引擎审计

目标 Interface 16001，《魔兽世界：无限》。本插件不反编译游戏，不读取游戏内存或个人数据；从公开 UI 源码识别官方框架 API。

## 原版 WowCNInput

[上游固定版本 e6b2ced](https://github.com/wigmox/WowCNInput/tree/e6b2ced)，GPLv3。
- [Core/Event.lua](https://github.com/wigmox/WowCNInput/blob/e6b2ced/Core/Event.lua)：显式 TargetBoxes 包含聊天/宏/好友/邮件及旧拍卖 BrowseName，但没有现代原生背包搜索。
- [Core/InputHandler.lua](https://github.com/wigmox/WowCNInput/blob/e6b2ced/Core/InputHandler.lua)：WowCNUI_UpdateDisplay 以已匹配码高亮、残余码灰色、10 选 1 页码呈现候选；WowCNInput_DoSelectWord 只消耗选中词的编码并保留剩余码。新版沿用连续选词与候选布局原则，现代 API 不复刻旧 1.12 的全局 this/arg1 或原事件处理器替换。
- [Core/IME_Engine.lua](https://github.com/wigmox/WowCNInput/blob/e6b2ced/Core/IME_Engine.lua)：WowCNDB_DynamicMatch 先完整词、再分词编码、最后前缀候选；并非上下文语言模型。新版保留完整与分段匹配，加有界整句组词；静态频率来自实际公开词库。

## 当前 Forever 原生背包实现

公开镜像 [Gethe/wow-ui-source@forever](https://github.com/Gethe/wow-ui-source/tree/forever)，本次核对固定 commit 2b3f09328bec9bc7ccc08aa3a15090d0307d86ac：

| 证据 | 实际行为 |
|---|---|
| [Blizzard_UIPanels_Game/Mainline/ContainerFrame.xml:306](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.xml#L306) | 全局 BagItemSearchBox，原生 BagSearchBoxTemplate、15 字限制 |
| [ContainerFrame.lua:1122](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua#L1122) | ContainerFrameMixin:UpdateSearchBox 把这一个搜索框原生 reparent 到背包/组合背包，显示或隐藏 |
| [ContainerFrame.lua:3043](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanels_Game/Mainline/ContainerFrame.lua#L3043) | 组合背包自己的搜索框定位与宽度 |
| [Blizzard_UIPanelTemplates/Mainline/UIPanelTemplates.xml:4](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanelTemplates/Mainline/UIPanelTemplates.xml#L4) | BagSearchBoxTemplate 自带 OnHide、OnTextChanged、OnChar |
| [Blizzard_UIPanelTemplates/Shared/UIPanelTemplatesShared.lua:7-30](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanelTemplates/Shared/UIPanelTemplatesShared.lua#L7-L30) | 原生隐藏清理/文本搜索与跨原生搜索栏同步，不要求 userChanged=true 才更新搜索 |

所以仅在原生 BagItemSearchBox 的父级确实为 ContainerFrameCombinedBags、可见且有焦点时追加输入回调；玩家明确选词后只改变此 EditBox 的文本与光标，让原生搜索自行运行。**插件不调用库存接口**，不读取/遍历背包物品，不接银行、拍卖、邮件或一般 EditBox，不改变原生最大输入长度、布局、搜索回调或隐藏回调。首次登录及原生组件 ADDON_LOADED 兼容加载顺序。

## 真实静态词频、授权与可复现性

保留 Wigmox 原静态词库及 GPLv3。新增的 Forever/StaticWeights.lua 仅转换自公开 GPLv3 [雾凇拼音 cn_dicts@1b6b7d8f02889df9a7fb17e6597bcb4b3835c8f9](https://github.com/iDvel/rime-ice/tree/1b6b7d8f02889df9a7fb17e6597bcb4b3835c8f9/cn_dicts)；[上游许可证](https://github.com/iDvel/rime-ice/blob/1b6b7d8f02889df9a7fb17e6597bcb4b3835c8f9/LICENSE)。

- base.dict.yaml Git blob b5b7f1ddf942c23424879fd1841867112debce2c，8105.dict.yaml b2e80ec5231c972898e573b412f0378320b08adb：对原插件同一拼音/词条保留真实整数权重；附加规则为 2–6 汉字且原 base 权重≥30000 的高权重词。共 91,702 项，71,706 拼音键。
- ext.dict.yaml ac77e2465ba277780581928ffc6601baf89751ad：原扩展中许多词仅有默认权重 100，不当作真实频率。按一汉字前缀加原 WoW 同音同字 2–4 字词的客观过滤规则补充 442 个词典词，去除已有与有权重重复。例如词典本身含有「打副本」但不虚构其词频。
- 权重是公开词典的原始静态权重，不等同实时使用概率，不利用玩家输入、游戏日志或个人词库。对于缺少明确权重的词，算法使用分词启发式成本和原字典顺序。

再生成：从上述固定版本自行下载三个公开文件至独立目录（不使用系统输入法个人目录），运行 python3 tests/generate_static_dict.py /path/to/public/cn_dicts。生成器校验上述 Git blob 哈希，确定性筛选/排序。

## 离线验收和人工测试界限

在真实 Lua 5.1 及公开静态数据中，53 条引擎断言、两套 ChatEdit 与 ChatFrameUtil mock 各 35 条断言，共 123/123 通过。500 次混合查询 0.657s；含 64 键边界的一组长句查询单次最大 5.025ms（本机数据，实机 UI 时延未测）。原生框架定位与实际回调源码比对成功，不等于客户端实机已测试。

人工 /reload 后检查：
1. 聊天 nihk、womfyiqiqudafubf，选词只上屏，不发送，普通回车自行提交；英文和命令直通。
2. 打开原生组合背包，点击搜索框，输入合适物品的自然码，选择候选，原生过滤及时刷新；清空、关闭、重开。
3. 候选面板在组合背包外侧，长句可读，显示高亮、页码；退格、翻页、分段/重选正确。
4. 如果某次首选同音词不理想，选择其他候选或分段；没有上下文模型，不可承诺任意长句都正确。

无需自动发聊天、重启游戏、多开或修改客户端设置。源代码免费公开，实际运营规则参阅 README；无专门官方授权，不能保证运营方对任何插件的未来决定。


## 0.3.0-forever.3 用户反馈：翻页与候选标签

原 .2 的 Composer:change 在翻页判定之前就要求 userInput 为 true 且游标已移动到新文本末尾，未处理加号。若 OnTextChanged 先于游标更新或 OnChar、或原生程序回调改变 userInput，就会清空组合状态。上游 [Core/InputHandler.lua:307-322](https://github.com/wigmox/WowCNInput/blob/e6b2ced/Core/InputHandler.lua#L307-L322) 则是识别用户追加的分页键后还原文本，不依赖游标先更新。现服 [BagSearch_OnChar](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_UIPanelTemplates/Shared/UIPanelTemplatesShared.lua#L33-L49) 仅在检测到至少四个重复字符时主动清焦点；[ChatFrameEditBox OnTextChanged/OnChar](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_ChatFrameBase/Shared/ChatFrameEditBox.lua#L486-L533) 保留原生解析和可能发生的程序 SetText。未在用户游戏里记录事件，因此不声称已观察到该次具体事件顺序。

新版只追加 OnChar hook，与已有 OnTextChanged hook 协调：手工分页确认后仅去除实际追加的分页键，支持 - / = / +；OnChar 与 OnTextChanged 谁先发生都可合并为一次操作，必要时下一帧确认。用户字符已到但游标仍处于原末尾、原生输入长度满、随后程序回调或重复通知均可处理。无有效候选、英文模式、程序写入和粘贴、中间编辑均保留原行为。操作不改变焦点、不发言、不调用库存、按键模拟或原生输入绑定。候选的内部整句排序和分段保持不变，只去掉可见标签。

实际词库 ceui（自然码 测试）有16条、两页，第1页首候选“测试”、第2页“测”；ni 有23条、三页，用于证明一次按键只翻一页。Lua 5.1 离线验证 67 引擎断言、两套现代 API mock（每套 428 断言），共 923/923，通过9项运行 Lua 文件的 TOC/禁用 API 静态检查。既覆盖聊天，也覆盖用户已实测有候选的组合背包。新版真实按键仍需用户自行 /reload 后验证。


## 0.3.0-forever.4 用户反馈：去除双列交错

参考成熟 [Fcitx 5 Classic UI](https://fcitx-im.org/wiki/Special:MyLanguage/Fcitx_5_Theme) 的候选窗：水平列表连续排列，垂直列表单列排列，按文本测量加边距定大小。现服公开 [SimpleFontStringAPIDocumentation.lua](https://github.com/Gethe/wow-ui-source/blob/2b3f09328bec9bc7ccc08aa3a15090d0307d86ac/Interface/AddOns/Blizzard_APIDocumentationGenerated/SimpleFontStringAPIDocumentation.lua) 明确包含 GetFont、GetStringHeight、GetStringWidth、GetUnboundedStringWidth、SetWordWrap、SetNonSpaceWrap 与 SetJustifyV；使用这些原生字体接口测量候选/拼音，使用保守备用计量，不缩字体。

独立纯几何模块 Forever/CandidateLayout.lua 以自然候选顺序计算每页最多 5 项、短词水平单行或长整句/宽度不足时单列竖排；无双列交错。页内数字 1–5、空格，其他数字不选择隐藏词。长句在窄宽度换行，而非截断；候选窗仅按内容需要定宽/高，原生组合背包优先停在外侧。首选青色高亮、拼音、模式、页码和翻页提示均保留，不修改游戏其他布局。

真实 ceui 16 候选现在为 5/5/5/1（4页），各页首项分别“测试、策是、测、恻”；ni 23候选为5页。Lua 5.1 离线 77 引擎断言和两套原生 UI/几何模拟各786断言（共1649/1649）：逐页、边界、1–5、6/0、全部 .3 翻页回调顺序、单行几何与单列顺序、不重叠、长句换行及组合背包外侧放置均通过。真实客户端的最终布局和字体测量仍需用户手工 /reload 验证。

## 0.3.0-forever.5 用户反馈：去除输入方式标题

只修改候选窗的展示和几何。取消自然码双拼/全拼的标题与占宽；拼音左对齐、页码右对齐，长拼音必要时换行。候选项、字号、颜色、操作提示和输入模式保持不变。

Lua 5.1 验收：77 引擎断言 + 两套 UI mock 各 1292 断言，共 2661/2661；TOC 静态检查通过。短拼音仍为紧凑单行，窄布局保持单列；拼音/页码同排、无方案标题且不重叠。实机仍需人工 /reload。
