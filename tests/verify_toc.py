"""Validate the allowlisted runtime; this is not a substitute for human game testing."""
import pathlib
import re
import xml.etree.ElementTree as ET

root = pathlib.Path(__file__).resolve().parents[1]
toc = (root / "WowCNInput.toc").read_text()
assert re.search(r"^## Interface: 16001$", toc, re.M)
assert re.search(r"^## SavedVariables: WowCNForeverSettings$", toc, re.M)
loaded = [root / line.strip().replace("\\", "/") for line in toc.splitlines() if line.strip() and not line.startswith("#")]
assert len(loaded) == 10
assert all(p.exists() and p.suffix == ".lua" for p in loaded)
assert all(p.parent.name in {"Forever", "Pinyin"} for p in loaded)
for p in loaded:
    # Static surface check of executable Lua; no hidden binaries, server chat
    # APIs, automation, OS/filesystem/network or player data access.
    src = p.read_text()
    forbidden = r"\b(?:SendChatMessage|SendAddonMessage|RunMacroText|RunScript|CastSpellByName|AttackTarget|UnitName|GetGuildRosterInfo|loadstring|require)\s*\(|\b(?:io|os|socket|C_ChatInfo|C_BattleNet|C_Container)\."
    assert not re.search(forbidden, src), p
ET.parse(root / "Bindings.xml")
print("TOC / allowlisted runtime / forbidden API surface: PASS (10 Lua files)")
