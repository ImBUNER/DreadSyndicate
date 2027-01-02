-- DreadSyndicate: Official WoW Forever 1.60.1 Zones (54 zones + 4 BGs), Classes & Economy Helpers

local _, DS = ...
DS.Data = {}

-- Official WoW Forever 1.60.1 Open-World Zones (canonical uiMapID -> ES & EN)
-- Includes the 4 WoW Forever custom/expanded zones: Riverglades, Mount Hyjal, Zephras Isle, Shen'dralas
DS.Data.ZONES = {
    -- Eastern Kingdoms
    [1416] = { es = "Montañas de Alterac",          en = "Alterac Mountains" },
    [1417] = { es = "Tierras Altas de Arathi",      en = "Arathi Highlands" },
    [1418] = { es = "Tierras Inhóspitas",           en = "Badlands" },
    [1419] = { es = "Las Tierras Devastadas",       en = "Blasted Lands" },
    [1428] = { es = "Las Estepas Ardientes",        en = "Burning Steppes" },
    [1430] = { es = "Paso de la Muerte",            en = "Deadwind Pass" },
    [1426] = { es = "Dun Morogh",                   en = "Dun Morogh" },
    [1431] = { es = "Bosque del Ocaso",             en = "Duskwood" },
    [1423] = { es = "Tierras de la Peste del Este", en = "Eastern Plaguelands" },
    [1429] = { es = "Bosque de Elwynn",             en = "Elwynn Forest" },
    [1424] = { es = "Laderas de Trabalomas",        en = "Hillsbrad Foothills" },
    [1455] = { es = "Forjaz",                       en = "Ironforge" },
    [1432] = { es = "Loch Modan",                   en = "Loch Modan" },
    [1433] = { es = "Montañas Crestagrana",         en = "Redridge Mountains" },
    [1427] = { es = "La Garganta de Fuego",         en = "Searing Gorge" },
    [1421] = { es = "Bosque de Argénteos",          en = "Silverpine Forest" },
    [1453] = { es = "Ciudad de Ventormenta",        en = "Stormwind City" },
    [1434] = { es = "Vega de Tuercespina",          en = "Stranglethorn Vale" },
    [1435] = { es = "Pantano de las Penas",         en = "Swamp of Sorrows" },
    [1425] = { es = "Tierras del Interior",         en = "The Hinterlands" },
    [1420] = { es = "Claros de Tirisfal",           en = "Tirisfal Glades" },
    [1458] = { es = "Entrañas",                     en = "Undercity" },
    [1422] = { es = "Tierras de la Peste del Oeste",en = "Western Plaguelands" },
    [1436] = { es = "Páramos de Poniente",          en = "Westfall" },
    [1437] = { es = "Los Humedales",                en = "Wetlands" },
    -- Kalimdor
    [1440] = { es = "Vallefresno",                  en = "Ashenvale" },
    [1447] = { es = "Azshara",                      en = "Azshara" },
    [1439] = { es = "Costa Oscura",                 en = "Darkshore" },
    [1457] = { es = "Darnassus",                    en = "Darnassus" },
    [1443] = { es = "Desolace",                     en = "Desolace" },
    [1411] = { es = "Durotar",                      en = "Durotar" },
    [1445] = { es = "Marjal Revolcafango",          en = "Dustwallow Marsh" },
    [1448] = { es = "Frondavil",                    en = "Felwood" },
    [1444] = { es = "Feralas",                      en = "Feralas" },
    [1450] = { es = "Claro de la Luna",             en = "Moonglade" },
    [1412] = { es = "Mulgore",                      en = "Mulgore" },
    [1454] = { es = "Orgrimmar",                    en = "Orgrimmar" },
    [1451] = { es = "Silithus",                     en = "Silithus" },
    [1442] = { es = "Sierra Espolón",               en = "Stonetalon Mountains" },
    [1446] = { es = "Tanaris",                      en = "Tanaris" },
    [1438] = { es = "Teldrassil",                   en = "Teldrassil" },
    [1413] = { es = "Los Baldíos",                  en = "The Barrens" },
    [1441] = { es = "Las Mil Agujas",               en = "Thousand Needles" },
    [1456] = { es = "Cima del Trueno",              en = "Thunder Bluff" },
    [1449] = { es = "Cráter de Un'Goro",            en = "Un'Goro Crater" },
    [1452] = { es = "Cuna del Invierno",            en = "Winterspring" },
    -- WoW Forever Exclusive / Expanded Zones (mapped by name fallback if uiMapID differs)
    [9001] = { es = "Clarofluvial",                 en = "Riverglades" },
    [9002] = { es = "Monte Hyjal",                  en = "Mount Hyjal" },
    [9003] = { es = "Isla de Zephras",              en = "Zephras Isle" },
    [9004] = { es = "Shen'dralas",                  en = "Shen'dralas" },
    -- Contested Raid / Hub Outdoors
    [1414] = { es = "Kalimdor",                     en = "Kalimdor" },
    [1415] = { es = "Reinos del Este",              en = "Eastern Kingdoms" },
    [1459] = { es = "Montaña Roca Negra",           en = "Blackrock Mountain" },
    [1460] = { es = "Isla de Alcaz",                en = "Alcaz Island" },
}

-- Official WoW Forever 1.60.1 Battlegrounds (4 maps, incl. Darkspear Islands)
DS.Data.BATTLEGROUNDS = {
    WSG = { id = "WSG", es = "Garganta Grito de Guerra", en = "Warsong Gulch",      short = "WSG" },
    AB  = { id = "AB",  es = "Cuenca de Arathi",         en = "Arathi Basin",       short = "AB"  },
    DSI = { id = "DSI", es = "Islas Lanza Negra",        en = "Darkspear Islands",  short = "DSI" },
    AV  = { id = "AV",  es = "Valle de Alterac",         en = "Alterac Valley",     short = "AV"  },
}

DS.Data.CLASSES = {
    WARRIOR = { es = "Guerrero",  en = "Warrior", color = { 0.78, 0.61, 0.43 }, hex = "FFC79C6E" },
    PALADIN = { es = "Paladín",   en = "Paladin", color = { 0.96, 0.55, 0.73 }, hex = "FFF58CBA" },
    HUNTER  = { es = "Cazador",   en = "Hunter",  color = { 0.67, 0.83, 0.45 }, hex = "FFABD473" },
    ROGUE   = { es = "Pícaro",    en = "Rogue",   color = { 1.00, 0.96, 0.41 }, hex = "FFFFF569" },
    PRIEST  = { es = "Sacerdote", en = "Priest",  color = { 1.00, 1.00, 1.00 }, hex = "FFFFFFFF" },
    SHAMAN  = { es = "Chamán",    en = "Shaman",  color = { 0.00, 0.44, 0.87 }, hex = "FF0070DE" },
    MAGE    = { es = "Mago",      en = "Mage",    color = { 0.41, 0.80, 0.94 }, hex = "FF69CCF0" },
    WARLOCK = { es = "Brujo",     en = "Warlock", color = { 0.58, 0.51, 0.79 }, hex = "FF9482C9" },
    DRUID   = { es = "Druida",    en = "Druid",   color = { 1.00, 0.49, 0.04 }, hex = "FFFF7D0A" },
}

-- Lookup index by lowercase ES/EN zone name
DS.Data.ZONE_BY_NAME = {}
for id, z in pairs(DS.Data.ZONES) do
    DS.Data.ZONE_BY_NAME[z.es:lower()] = id
    DS.Data.ZONE_BY_NAME[z.en:lower()] = id
end

function DS.Data.GetZoneName(mapID, fallbackName)
    local lang = DS.GetLang()
    local z = mapID and DS.Data.ZONES[mapID]
    if z then
        return lang == "ES" and z.es or z.en
    end
    if fallbackName and fallbackName ~= "" then
        local byName = DS.Data.ZONE_BY_NAME[fallbackName:lower()]
        if byName and DS.Data.ZONES[byName] then
            local zz = DS.Data.ZONES[byName]
            return lang == "ES" and zz.es or zz.en
        end
        return fallbackName
    end
    if mapID and _G.C_Map and _G.C_Map.GetMapInfo then
        local info = _G.C_Map.GetMapInfo(mapID)
        if info and info.name and not DS.IsSecret(info.name) then
            return info.name
        end
    end
    return lang == "ES" and "Azeroth" or "Azeroth"
end

function DS.Data.ZoneMatchesSearch(mapID, fallbackName, query)
    query = DS.Trim(query or ""):lower()
    if query == "" then return true end
    local z = mapID and DS.Data.ZONES[mapID]
    if z then
        if z.es:lower():find(query, 1, true) or z.en:lower():find(query, 1, true) then
            return true
        end
    end
    if fallbackName and fallbackName:lower():find(query, 1, true) then
        return true
    end
    return false
end

local function FoldAccents(s)
    s = DS.Trim(DS.SafeStr(s, "")):lower()
    s = s:gsub("á", "a"):gsub("é", "e"):gsub("í", "i"):gsub("ó", "o"):gsub("ú", "u")
    s = s:gsub("Á", "a"):gsub("É", "e"):gsub("Í", "i"):gsub("Ó", "o"):gsub("Ú", "u")
    return s
end

function DS.Data.ResolveBGKey(rawName)
    local s = FoldAccents(rawName)
    if s:find("darkspear") or s:find("lanza negra") or s:find("sombrelance") or s:find("dunkelspeer") or s == "dsi" then return "DSI" end
    if s:find("arathi") or s == "ab" then return "AB" end
    if s:find("alterac") or s == "av" then return "AV" end
    if s:find("warsong") or s:find("grito de guerra") or s == "wsg" then return "WSG" end
    return "WSG"
end

function DS.Data.GetBGName(key)
    local bg = DS.Data.BATTLEGROUNDS[key]
    if not bg then return DS.SafeStr(key, "Battleground") end
    return DS.GetLang() == "ES" and bg.es or bg.en
end

DS.Data.RACES = {
    HUMAN    = { es = "Humano",           en = "Human" },
    DWARF    = { es = "Enano",            en = "Dwarf" },
    NIGHTELF = { es = "Elfo de la Noche", en = "Night Elf" },
    GNOME    = { es = "Gnomo",            en = "Gnome" },
    HIGHELF  = { es = "Alto Elfo",        en = "High Elf" },
    DRAENEI  = { es = "Draenei",          en = "Draenei" },
    ORC      = { es = "Orco",             en = "Orc" },
    SCOURGE  = { es = "No-muerto",        en = "Undead" },
    UNDEAD   = { es = "No-muerto",        en = "Undead" },
    TAUREN   = { es = "Tauren",           en = "Tauren" },
    TROLL    = { es = "Trol",             en = "Troll" },
    GOBLIN   = { es = "Goblin",           en = "Goblin" },
    BLOODELF = { es = "Elfo de Sangre",   en = "Blood Elf" },
}

function DS.Data.GetClassName(classFile)
    local c = DS.Data.CLASSES[(classFile or ""):upper()]
    if not c then return DS.SafeStr(classFile, "") end
    return DS.GetLang() == "ES" and c.es or c.en
end

function DS.Data.GetClassHex(classFile)
    local c = DS.Data.CLASSES[(classFile or ""):upper()]
    return c and c.hex or "FFD8D2C5"
end

function DS.Data.GetRaceName(raceFile)
    local key = DS.SafeStr(raceFile, ""):gsub("[%s%-_]+", ""):upper()
    if key == "" then return "" end
    local r = DS.Data.RACES[key]
    if r then return DS.GetLang() == "ES" and r.es or r.en end
    return DS.SafeStr(raceFile, "")
end

function DS.Data.FindClassToken(label)
    local raw = DS.Trim(DS.SafeStr(label, ""))
    if raw == "" then return "" end
    local up = raw:upper()
    if DS.Data.CLASSES[up] then return up end
    local target = FoldAccents(raw)
    for tok, info in pairs(DS.Data.CLASSES) do
        if FoldAccents(info.es) == target or FoldAccents(info.en) == target then
            return tok
        end
    end
    return up
end

function DS.Data.FindRaceToken(label)
    local raw = DS.Trim(DS.SafeStr(label, ""))
    if raw == "" then return "" end
    local compact = raw:gsub("[%s%-_]+", ""):upper()
    if DS.Data.RACES[compact] then return compact end
    local target = FoldAccents(raw)
    for tok, info in pairs(DS.Data.RACES) do
        if FoldAccents(info.es) == target or FoldAccents(info.en) == target then
            return tok
        end
    end
    return raw
end

function DS.Data.FormatUnitMeta(level, classFile, raceFile)
    local parts = {}
    local lvl = tonumber(level) or 0
    if lvl > 0 then
        parts[#parts + 1] = (DS.GetLang() == "ES" and "Nv. " or "Lv. ") .. tostring(lvl)
    end
    local cls = DS.Data.GetClassName(classFile)
    if cls ~= "" then
        parts[#parts + 1] = "|c" .. DS.Data.GetClassHex(classFile) .. cls .. "|r"
    end
    local race = DS.Data.GetRaceName(raceFile)
    if race ~= "" then
        parts[#parts + 1] = race
    end
    return table.concat(parts, " · ")
end

function DS.Data.GetInstanceTag(instanceType)
    local t = DS.SafeStr(instanceType, "none"):lower()
    local es = (DS.GetLang() == "ES")
    if t == "party" then return es and "Mazmorra" or "Dungeon" end
    if t == "raid"  then return es and "Banda"    or "Raid" end
    if t == "pvp"   then return "BG" end
    if t == "arena" then return "Arena" end
    if t == "scenario" then return es and "Instancia" or "Instance" end
    return ""
end

function DS.Data.GetCurrentPlayerLocation()
    local mapID = 0
    local x, y = 0, 0
    local zoneText = ""
    local instanceType = "none"

    if _G.IsInInstance then
        local okInst, inInst, iType = pcall(_G.IsInInstance)
        if okInst and DS.SafeBool(inInst, false) then
            local cleanType = DS.SafeStr(iType, "none"):lower()
            if cleanType ~= "" then instanceType = cleanType end
        end
    end

    if instanceType ~= "none" and _G.GetInstanceInfo then
        local okInfo, instName, iType = pcall(_G.GetInstanceInfo)
        if okInfo then
            local n = DS.Trim(DS.SafeStr(instName, ""))
            if n ~= "" then zoneText = n end
            local ct = DS.SafeStr(iType, ""):lower()
            if ct ~= "" and ct ~= "none" then instanceType = ct end
        end
    end

    if _G.C_Map and _G.C_Map.GetBestMapForUnit then
        local m = _G.C_Map.GetBestMapForUnit("player")
        if m and not DS.IsSecret(m) then
            mapID = m
            if instanceType == "none" and _G.C_Map.GetPlayerMapPosition then
                local okPos, pos = pcall(_G.C_Map.GetPlayerMapPosition, mapID, "player")
                if okPos and pos then
                    local px, py
                    if pos.GetXY then
                        px, py = pos:GetXY()
                    else
                        px, py = pos.x, pos.y
                    end
                    if px and py and not DS.IsSecret(px) and not DS.IsSecret(py) then
                        x = math.floor(px * 1000 + 0.5) / 10
                        y = math.floor(py * 1000 + 0.5) / 10
                    end
                end
            end
        end
    end

    if zoneText == "" and _G.GetRealZoneText then
        zoneText = DS.Trim(DS.SafeStr(_G.GetRealZoneText(), ""))
    end
    if zoneText == "" and _G.GetZoneText then
        zoneText = DS.Trim(DS.SafeStr(_G.GetZoneText(), ""))
    end
    if mapID == 0 and zoneText ~= "" then
        mapID = DS.Data.ZONE_BY_NAME[zoneText:lower()] or 0
    end
    return mapID, x, y, zoneText, instanceType
end
