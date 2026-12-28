local f = CreateFrame("Frame")

local VERSION = 2
local TRACKED = { 49426, 47241, 44990 } -- Frost, Triumph, Champion's Seal
local DAILY_HEROIC = 262                -- Random Lich King Heroic

local function char()
  CharTrackerDB = CharTrackerDB or {}
  local k = GetRealmName() .. " - " .. UnitName("player")
  local c = CharTrackerDB[k]
  if not c or c.v ~= VERSION then
    c = { v = VERSION, currency = {}, icons = {}, raids = {}, bank = c and c.bank }
    CharTrackerDB[k] = c
  end
  return c
end

local function iconName(texture)
  return texture and string.lower(string.match(texture, "([^\\]+)$"))
end

-- race in wowsims format; the game calls Undead "Scourge"
local function simRace()
  local _, race = UnitRace("player")
  if not race then return nil end
  return "Race" .. (race == "Scourge" and "Undead" or race)
end

local function saveBasic()
  local c = char()
  c.name, c.realm = UnitName("player"), GetRealmName()
  c.class = select(2, UnitClass("player"))
  c.race = simRace()
  c.level = UnitLevel("player")
  c.gold = math.floor(GetMoney() / 10000)
  c.updated = time()
end

local function saveCurrency()
  local c = char()
  -- collapsed headers hide their rows, so expand them first
  for i = GetCurrencyListSize(), 1, -1 do
    local _, isHeader, isExpanded = GetCurrencyListInfo(i)
    if isHeader and not isExpanded then ExpandCurrencyList(i, 1) end
  end
  if GetCurrencyListSize() == 0 then return end -- not loaded yet, keep old values
  local t, names = {}, {}
  for _, id in ipairs(TRACKED) do
    t[id] = 0
    c.icons[id] = iconName(GetItemIcon(id))
  end
  for i = 1, GetCurrencyListSize() do
    local name, isHeader, _, _, _, count, extra, _, id = GetCurrencyListInfo(i)
    if extra == 1 then id = 43307 elseif extra == 2 then id = 43308 end
    if not isHeader and id and id > 0 then
      t[id], names[id] = count, name
      if extra == 2 then
        c.icons[id] = "pvpcurrency-honor-" .. string.lower(UnitFactionGroup("player") or "alliance")
      else
        c.icons[id] = iconName(GetItemIcon(id))
      end
    end
  end
  -- arena points are recorded even when the currency list has no row for them
  t[43307] = GetArenaCurrency() or 0
  c.currency, c.currencyNames = t, names
end

-- only ever records "done": before the server answers the API says false,
-- and an old record expires by itself at the daily reset
local function saveDaily()
  local doneToday = GetLFGDungeonRewards(DAILY_HEROIC)
  local left = GetQuestResetTime()
  if doneToday and left and left > 0 then
    char().daily = { reset = time() + left }
  end
end

local function requestDaily()
  if RequestLFDPlayerLockInfo then RequestLFDPlayerLockInfo() end
end

-- weekly raid quests from Archmage Lan'dalock: ids 24579-24590
local function isWeekly(id) return id and id >= 24579 and id <= 24590 end
local weeklyTitles = {} -- title -> id, in case the log header is collapsed at turn in

local function saveWeekly()
  local collapsed = false
  for i = 1, GetNumQuestLogEntries() do
    local title, _, _, _, isHeader, isCollapsed, isComplete, _, id = GetQuestLogTitle(i)
    if isHeader then
      collapsed = collapsed or isCollapsed
    elseif isWeekly(id) then
      weeklyTitles[title] = id
      char().weekly = { id = id, title = title, state = isComplete == 1 and "complete" or "taken", at = time() }
      return
    end
  end
  -- not in the log: forget an abandoned quest, but keep a turned in one
  local c = char()
  if not collapsed and c.weekly and c.weekly.state ~= "done" then c.weekly = nil end
end

hooksecurefunc("GetQuestReward", function()
  local title = GetTitleText()
  local c = char()
  local id = weeklyTitles[title] or (c.weekly and c.weekly.title == title and c.weekly.id)
  if id then c.weekly = { id = id, title = title, state = "done", at = time() } end
end)

local PROFESSIONS = {}
for name in string.gmatch("Alchemy Blacksmithing Enchanting Engineering Herbalism Inscription "
    .. "Jewelcrafting Leatherworking Mining Skinning Tailoring", "%a+") do
  PROFESSIONS[name] = true
end

local expanding = false
local function saveProfessions()
  if expanding then return end
  expanding = true
  for i = GetNumSkillLines(), 1, -1 do
    local _, isHeader, isExpanded = GetSkillLineInfo(i)
    if isHeader and not isExpanded then ExpandSkillHeader(i) end
  end
  expanding = false
  local t = {}
  for i = 1, GetNumSkillLines() do
    local name, isHeader, _, rank = GetSkillLineInfo(i)
    if not isHeader and PROFESSIONS[name] then t[name] = rank end
  end
  char().professions = t
end

local function saveRaids()
  local c = char()
  local t = {}
  for i = 1, GetNumSavedInstances() do
    local name, _, reset, difficulty, locked, extended, _, isRaid, size = GetSavedInstanceInfo(i)
    if isRaid and (locked or extended) then
      table.insert(t, { name = name, size = size, heroic = difficulty >= 3, reset = time() + reset })
    end
  end
  c.raids = t
end

local SOUL_BAG = 4   -- bag family of warlock bags that hold only Soul Shards

local function scan(bags)
  local result, index = { items = {}, updated = time() }, 0
  for _, bag in ipairs(bags) do
    local _, family = GetContainerNumFreeSlots(bag)
    for slot = 1, family == SOUL_BAG and 0 or GetContainerNumSlots(bag) do
      index = index + 1
      local link = GetContainerItemLink(bag, slot)
      if link then
        local texture, count = GetContainerItemInfo(bag, slot)
        local id, ench, rand = string.match(link, "item:(%d+):(%-?%d+):%-?%d+:%-?%d+:%-?%d+:%-?%d+:(%-?%d+)")
        local name, _, quality = GetItemInfo(link)
        result.items[index] = {
          id = tonumber(id), ench = tonumber(ench), rand = tonumber(rand),
          name = name, count = count, quality = quality, icon = iconName(texture),
        }
      end
    end
  end
  result.size = index
  return result
end

local BAGS = { 0, 1, 2, 3, 4 }
local BANK = { -1, 5, 6, 7, 8, 9, 10, 11 }
local ready, bankOpen, dirty, wait = false, false, false, 0

local function saveContainers()
  char().bags = scan(BAGS)
  if bankOpen then char().bank = scan(BANK) end
end

-- BAG_UPDATE fires in bursts, so scan once, a second after the last change
f:SetScript("OnUpdate", function(self, elapsed)
  if not dirty then return end
  wait = wait - elapsed
  if wait <= 0 then
    dirty = false
    saveBasic() -- money may not be available yet right after login
    saveDaily()
    saveContainers()
  end
end)

f:SetScript("OnEvent", function(self, event)
  if event == "PLAYER_ENTERING_WORLD" then
    ready = true
    saveBasic()
    saveCurrency()
    saveProfessions()
    saveWeekly()
    RequestRaidInfo()
    requestDaily()
    dirty, wait = true, 1
  elseif not ready then
    return
  elseif event == "PLAYER_LOGOUT" then
    -- GetMoney() and friends can return 0 here, so only touch the timestamp
    char().updated = time()
  elseif event == "QUEST_LOG_UPDATE" then
    saveWeekly()
  elseif event == "SKILL_LINES_CHANGED" then
    saveProfessions()
  elseif event == "UPDATE_INSTANCE_INFO" then
    saveRaids()
  elseif event == "CURRENCY_DISPLAY_UPDATE" then
    saveCurrency()
  elseif event == "RAID_INSTANCE_WELCOME" then
    RequestRaidInfo()
  elseif event == "LFG_COMPLETION_REWARD" then
    requestDaily()
    dirty, wait = true, 2
  elseif event == "LFG_UPDATE_RANDOM_INFO" then
    saveDaily()
  elseif event == "BANKFRAME_OPENED" then
    bankOpen = true
    saveContainers()
  elseif event == "BANKFRAME_CLOSED" then
    bankOpen, dirty = false, false
  elseif event == "BAG_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED" then
    dirty, wait = true, 1
  else
    saveBasic()
  end
end)
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_MONEY", "PLAYER_LEVEL_UP", "PLAYER_LOGOUT",
    "CURRENCY_DISPLAY_UPDATE", "UPDATE_INSTANCE_INFO", "RAID_INSTANCE_WELCOME",
    "BAG_UPDATE", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
    "SKILL_LINES_CHANGED", "LFG_COMPLETION_REWARD", "LFG_UPDATE_RANDOM_INFO", "QUEST_LOG_UPDATE" }) do
  f:RegisterEvent(e)
end


-- ---- talents, glyphs and Equipment Manager sets ----
-- slot order of the wowsims export; bank items are deliberately skipped
local SLOTS = { 1, 2, 3, 15, 5, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }

local function talents(group)
  local name, icon, best, trees = nil, nil, 0, {}
  for tab = 1, GetNumTalentTabs() do
    local tabName, tabIcon, points = GetTalentTabInfo(tab, false, false, group)
    if points > best then name, icon, best = tabName, tabIcon, points end
    local list = {}
    for i = 1, GetNumTalents(tab) do
      local _, _, tier, column, rank = GetTalentInfo(tab, i, false, false, group)
      table.insert(list, { pos = tier * 10 + column, rank = rank })
    end
    table.sort(list, function(a, b) return a.pos < b.pos end)
    local s = ""
    for _, t in ipairs(list) do s = s .. t.rank end
    trees[tab] = (string.gsub(s, "0+$", ""))
  end
  return name, icon, table.concat(trees, "-")
end

local function glyphs(group)
  local result, count = {}, { 0, 0 }
  for socket = 1, GetNumGlyphSockets() do
    local _, kind, spell = GetGlyphSocketInfo(socket, group)
    if spell then
      count[kind] = count[kind] + 1
      result[(kind == 1 and "major" or "minor") .. count[kind]] = spell -- spell id
    end
  end
  return result
end

-- an empty set: every slot is ignored while saving. An existing set is never touched
-- No set at all may also mean "not loaded yet", so nothing is created then.
-- With at least one set visible the list is there and a missing name is real.
local function createSet(name, texture)
  if GetNumEquipmentSets() == 0 or GetEquipmentSetInfoByName(name) or GetNumEquipmentSets() >= 10 or InCombatLockdown() then return end
  local index = 1
  for i = 1, GetNumMacroIcons() do
    if iconName(GetMacroIconInfo(i)) == iconName(texture) then index = i break end
  end
  for slot = 1, 19 do EquipmentManagerIgnoreSlotForSave(slot) end
  SaveEquipmentSet(name, index)
  EquipmentManagerClearIgnoredSlotsForSave()
end

local function setItems(name)
  local locations = GetEquipmentSetLocations(name) or {}
  local items = {}
  for n, slot in ipairs(SLOTS) do
    local item, link = {}, nil
    local location = locations[slot]
    if location and location > 1 then
      local player, bank, bags, index, bag = EquipmentManager_UnpackLocation(location)
      if player and not bank then
        if bags then link = GetContainerItemLink(bag, index)
        else link = GetInventoryItemLink("player", index) end
      end
    end
    if link then
      local id, enchant = string.match(link, "item:(%d+):(%d+)")
      item.id = tonumber(id)
      if tonumber(enchant) > 0 then item.enchant = tonumber(enchant) end
      local gems, last = {}, 0
      for i = 1, 3 do
        local _, gem = GetItemGem(link, i)
        gems[i] = gem and tonumber(string.match(gem, "item:(%d+)")) or 0
        if gems[i] > 0 then last = i end
      end
      for i = 3, last + 1, -1 do gems[i] = nil end
      if last > 0 then item.gems = gems end
    end
    items[n] = item
  end
  return items
end

local function saveSpecs()
  local specs, used = {}, {}
  for group = 1, GetNumTalentGroups() do
    local name, icon, str = talents(group)
    if name then
      if used[name] then name = name .. " 2" end
      used[name] = true
      createSet(name, icon)
      specs[group] = { name = name, icon = iconName(icon), talents = str,
        glyphs = glyphs(group), items = setItems(name) }
    end
  end
  char().specs = specs
end

-- wait until things settle: sets and talents must be loaded before anything is created
local s, delay = CreateFrame("Frame"), nil
s:SetScript("OnEvent", function(self, event)
  if event == "PLAYER_ENTERING_WORLD" then delay = 5 elseif delay then delay = math.max(delay, 1) end
end)
s:SetScript("OnUpdate", function(self, elapsed)
  if not delay or delay < 0 then return end
  delay = delay - elapsed
  if delay < 0 then saveSpecs() end
end)
for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE", "ACTIVE_TALENT_GROUP_CHANGED",
    "GLYPH_ADDED", "GLYPH_REMOVED", "GLYPH_UPDATED", "EQUIPMENT_SETS_CHANGED",
    "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE" }) do
  s:RegisterEvent(e)
end

-- /ct prints all known characters in chat
SLASH_CHARTRACKER1 = "/ct"
SlashCmdList["CHARTRACKER"] = function()
  local all = {}
  for k, v in pairs(CharTrackerShared or {}) do all[k] = v end
  for k, v in pairs(CharTrackerDB or {}) do
    if v.v == VERSION and (not all[k] or v.updated > all[k].updated) then all[k] = v end
  end
  for k, v in pairs(all) do
    local cur, cd = {}, {}
    for _, id in ipairs(TRACKED) do
      local n = v.currency[id] or v.currency[tostring(id)] or 0
      table.insert(cur, (GetItemInfo(id) or id) .. ": " .. n)
    end
    for _, r in ipairs(v.raids or {}) do
      if r.reset > time() then
        table.insert(cd, r.name .. " " .. r.size .. (r.heroic and " HC" or ""))
      end
    end
    DEFAULT_CHAT_FRAME:AddMessage("|cffffd100" .. k .. "|r  " .. (v.gold or 0) .. "g | " ..
      table.concat(cur, ", ") .. " | CD: " .. table.concat(cd, ", "))
  end
end
