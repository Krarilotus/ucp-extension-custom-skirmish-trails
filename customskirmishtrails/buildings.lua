-- buildable_<building> of a mission: 1 makes the building available, 0 forbids it; empty keeps the
-- map's choice. A map keeps which buildings can be built in its building availability (map section
-- 1073, saved with the map and with every save). Once the mission's map has loaded, its values go
-- into that list and the game applies it to the build menu, so the mission's saves keep them.

local patches = require("customskirmishtrails.patches")

local buildings = {}

-- The buildings of the map's list in its order (the game's own list has 66 entries); false for
-- the keeps, which a mission can't change.
buildings.NAMES = {
  false, false, false, false, false,
  "lookout_tower", "perimeter_turret", "defense_turret", "square_tower", "round_tower",
  "stone_wall", "low_wall", "barracks", "mercenary_post", "armory",
  "small_wooden_gatehouse", "small_stone_gatehouse", "large_stone_gatehouse", "moat", "drawbridge",
  "brazier", "killing_pits", "pitch_ditch", "caged_war_dogs", "stables",
  "engineers_guild", "tunnelers_guild", "oil_smelter", "well", "water_pot",
  "catapult", "trebuchet", "siege_tower", "battering_ram", "portable_shield",
  "mangonel", "ballista", "stockpile", "quarry", "iron_mine",
  "pitch_rig", "marketplace", "blacksmiths_workshop", "armorers_workshop", "tanners_workshop",
  "fletchers_workshop", "poleturners_workshop", "hunters_post", "wheat_farm", "apple_orchard",
  "hops_farm", "dairy_farm", "granary", "mill", "bakery",
  "brewery", "inn", "woodcutters_hut", "hovel", "apothecary",
  "chapel", "church", "cathedral", "good_things", "bad_things",
  "fire_ballista",
}

local KNOWN = {}
for _, name in ipairs(buildings.NAMES) do
  if name then KNOWN["buildable_" .. name] = true end
end

---True when `column` is a buildable_ column of a building this version knows.
function buildings.known(column)
  return KNOWN[column] == true
end

local list, commit = nil, nil

function buildings.enable()
  if list == nil then
    list, commit = patches.bindBuildingAvailability()
  end
  return list ~= nil
end

---Applies the buildable_ values of the mission `entry` to the map that has just loaded.
function buildings.apply(entry)
  if list == nil or entry == nil then return end
  local changed = false
  for index, name in ipairs(buildings.NAMES) do
    local value = name and entry["buildable_" .. name] or nil
    if value ~= nil then
      core.writeSmallInteger(list + 2 * (index - 1), value)
      changed = true
    end
  end
  if changed then commit() end
end

return buildings
