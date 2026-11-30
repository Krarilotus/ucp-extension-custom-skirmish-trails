-- Door pictures on the trail screen: trail_visuals.mission_icons and the missions'
-- icon_locked / icon_available / icon_won / icon_hover, each optional. A mission shows its picture
-- of a state in place of the game's marker of that state: locked (its click is not taken) until the
-- trail reaches it, and, with an available picture, its date has come and its map is installed;
-- available after that, and hover in its place while the mouse is over the door; a won mission
-- draws its won picture over it. A door with an available picture has no marker of the selected
-- mission on it; trail_visuals.selected_icons, pictures of the sheet, play there in a loop instead.
-- For a state without a picture the game draws its own marker, so a mission without
-- icon looks as it does without a sheet, except outside the 800 x 600 view, where the game's markers
-- aren't drawn. A picture that would leave the screen at its left or right edge is not drawn. The game's
-- chicken stays; outside the view Trails draws it with the game's picture and position. A mission of the trail's route
-- (route.lua) that the game's furthest mission doesn't describe (a side mission, a parallel path)
-- is reached and won by the route and drawn only by its own pictures.
--
-- All sites lie in the trail screen's draw (render) and click functions, at the same offsets in
-- Stronghold Crusader.exe and Stronghold_Crusader_Extreme.exe.

local memory = require("customskirmishtrails.memory")
local patches = require("customskirmishtrails.patches")
local progress = require("customskirmishtrails.progress")
local scenario = require("customskirmishtrails.scenario")
local cst_io = require("customskirmishtrails.io")

local markers = {}

local STATES = { "locked", "available", "won", "hover" }
local SKIPPED = -1200 -- the score of a mission a chicken skipped

-- test edx, edx / mov [esp+14h], 0: the trail is in EDX, and ECX / EAX hold the trail screen's origin
-- ((width - 800) / 2, (height - 600) / 2), from which the click test measures a mission's position;
-- ESI / EDI hold the origin of the game's markers
local RENDER_SITE = { fn = "render", offset = 0x125, bytes = "85 D2 C7 44 24 14 00 00 00 00" }
local PICTURE = 100 -- the sheet's pictures are 100 x 100
-- the click test takes a mission within 10 pixels of its position; with door pictures, within 30
markers.HIT_HALF = 30
-- the click test's mouse position: "mov esi, [mouseX] / sub esi, [originX] / push edi / mov edi,
-- [mouseY] / sub edi, [originY]"
local MOUSE_SITE = { fn = "click", offset = 0x1C9, bytes = "8B 35 ? ? ? ? 2B 35 ? ? ? ? 57 8B 3D ? ? ? ? 2B 3D ? ? ? ?" }
local RENDER_SIZE = 10
-- the Warchest's next-mission marker: push sheet / mov ecx, screen / call draw (thiscall: sheet, picture, x, y)
local DRAW_SITE = { fn = "render", offset = 0x88F, bytes = "68 ? ? ? ? B9 ? ? ? ? E8 ? ? ? ?" }
-- the first trail's chicken on a skipped mission: "mov ecx, [eax + table]" (eax: the mission times 16),
-- the table of 16 bytes per mission that all three trails read (sheet, picture, x and y from the
-- marker's position), then "mov [drawMode], 0 / mov [drawSheet], ecx", which the draw of an
-- animation sheet reads
local SKIPPED_SITE = { fn = "render", offset = 0x2A3, bytes = "8B 88 ? ? ? ?" }
local SKIPPED_STATE_SITE = { fn = "render", offset = 0x2C3, bytes = "C7 05 ? ? ? ? 00 00 00 00 89 0D ? ? ? ?" }
-- in the draw: "mov eax, [esi*4 + firstFrames]" (a sheet's first picture) and "movsx eax, word [eax +
-- frames]" (a picture's width, 16 bytes per picture)
local DRAW_FRAMES = {
  first = { offset = 0x9, bytes = "8B 04 B5 ? ? ? ?" },
  widths = { offset = 0x6C, bytes = "0F BF 80 ? ? ? ?" },
}

-- furthest: "cmp [furthest], ebp" before the marker loop. scores: "cmp [ebp*4 + scores], -1200".
-- hit: "mov [selected], edx" when a click hits a mission; miss: "add edx, ebp", the next mission.
-- bound: "mov ebx, [furthest]", the last mission the click loop tries.
-- nextRow: "mov reg, [esi*8 + positions + 4]" between the next mission's shadow and marker: ESI holds
-- its row there.
-- flags: the calls that draw the game's markers: shadow, flag (or skipped) of each mission before
-- the furthest one (its row in EBP), the next mission's shadow and marker (its row in ESI). A shadow
-- draw takes one argument more.
-- knight: the calls that draw the marker of the selected mission (the knight in Crusader Extreme):
-- its shadow and marker on a won mission in the loop, then on the next or the last mission.
local SITES = {
  firstEditionTrail = {
    furthest = { fn = "render", offset = 0x137, bytes = "39 2D ? ? ? ? 0F 8E" },
    scores = { fn = "render", offset = 0x1AC, bytes = "81 3C AD ? ? ? ? 50 FB FF FF" },
    hit = { fn = "click", offset = 0x22A, bytes = "89 15 ? ? ? ?" },
    miss = { fn = "click", offset = 0x21E, bytes = "03 D5 83 FA" },
    bound = { fn = "click", offset = 0x1E6, bytes = "8B 1D ? ? ? ? 33 D2" },
    nextRow = { fn = "render", offset = 0x3CD, bytes = "8B 04 F5 ? ? ? ? 8B 0C F5" },
    flags = { 0x1F8, 0x2D9, 0x3C8, 0x3F3 },
    knight = { 0x1A7, 0x254, 0x340, 0x366 },
  },
  warchestTrail = {
    furthest = { fn = "render", offset = 0x653, bytes = "39 2D ? ? ? ? 0F 8E" },
    scores = { fn = "render", offset = 0x6A5, bytes = "81 3C AD ? ? ? ? 50 FB FF FF" },
    hit = { fn = "click", offset = 0x27B, bytes = "89 15 ? ? ? ?" },
    miss = { fn = "click", offset = 0x26F, bytes = "03 D5 83 FA" },
    bound = { fn = "click", offset = 0x239, bytes = "8B 1D ? ? ? ? 33 D2" },
    nextRow = { fn = "render", offset = 0x873, bytes = "8B 0C F5 ? ? ? ? 8B 14 F5" },
    flags = { 0x6DD, 0x77A, 0x86E, 0x899 },
    knight = { 0x6A0, 0x710, 0x7E6, 0x80C },
  },
  extremeTrail = {
    furthest = { fn = "render", offset = 0xAFA, bytes = "39 2D ? ? ? ? 0F 8E" },
    scores = { fn = "render", offset = 0xB4E, bytes = "81 3C AD ? ? ? ? 50 FB FF FF" },
    hit = { fn = "click", offset = 0x2CA, bytes = "89 15 ? ? ? ?" },
    miss = { fn = "click", offset = 0x2BE, bytes = "03 D5 83 FA" },
    bound = { fn = "click", offset = 0x288, bytes = "8B 1D ? ? ? ? 33 D2" },
    nextRow = { fn = "render", offset = 0xD1C, bytes = "8B 0C F5 ? ? ? ? 8B 14 F5" },
    flags = { 0xB86, 0xC23, 0xD17, 0xD42 },
    knight = { 0xB49, 0xBB9, 0xC8F, 0xCB5 },
  },
}
local FLAG_ARGUMENT_BYTES = { 0x14, 0x10, 0x14, 0x10 }
local FLAG_ROWS = { "ebp", "ebp", "esi", "esi" }
local FLAG_TABLES = { "hideWon", "hideWon", "hideNext", "hideNext" }

local MARKER_STUB = [[
  cmp byte [%s], 0
  je near DRAW_MARKER
  ret ARGUMENT_BYTES
]]

local CLICK_STUB = [[
  cmp byte [edx + LOCK_TABLE], 0
  jne near MISS
  mov dword [SELECTED_MISSION], edx
]]

local native = nil -- { render, sheet, screen, draw, mouse, skipped } once found
local detoured = false -- the trail screen's draw calls onRender
local frameCallback = nil
-- trailName -> { gm, smallGm, small, halves, count, pictures, locks, hideWon, hideNext, hideKnight, selected,
--   selectedIcons, positions, furthest, scores, route, reach, list, day, nextDay, seen, skips, version }
local doors = {}

local function siteOf(site)
  return patches.siteAddress(site, "door pictures")
end

local function resolveNative()
  if native == nil then
    local render, drawSite, mouse = siteOf(RENDER_SITE), siteOf(DRAW_SITE), siteOf(MOUSE_SITE)
    local draw = drawSite and (drawSite + 15 + core.readInteger(drawSite + 11)) & 0xFFFFFFFF
    native = render ~= nil and drawSite ~= nil and mouse ~= nil and {
      render = render,
      sheet = core.readInteger(drawSite + 1),
      screen = core.readInteger(drawSite + 6),
      draw = core.exposeCode(draw, 5, 1),
      mouse = { x = core.readInteger(mouse + 2), y = core.readInteger(mouse + 15) },
    } or false
    local skipped, state = siteOf(SKIPPED_SITE), siteOf(SKIPPED_STATE_SITE)
    local first, widths = DRAW_FRAMES.first, DRAW_FRAMES.widths
    if native and skipped and state and patches.matches(draw + first.offset, first.bytes)
        and patches.matches(draw + widths.offset, widths.bytes) then
      native.skipped = {
        table = core.readInteger(skipped + 2), mode = core.readInteger(state + 2), sheet = core.readInteger(state + 12),
        first = core.readInteger(draw + first.offset + 3), widths = core.readInteger(draw + widths.offset + 3),
      }
    elseif native then
      log(ERROR, "Trail chicken on doors outside the 800 x 600 view is off.")
    end
  end
  return native or nil
end

---Draws the game's chicken of skipped mission `slot` at `px`, `py` (its position) from the markers'
---origin `ox`, `oy`, as the game draws it inside the view; not when it would leave the screen's `width`.
local function drawSkipped(slot, px, py, ox, oy, width)
  local skipped = native.skipped
  local entry = skipped.table + slot * 16
  local sheet, picture = core.readInteger(entry), core.readInteger(entry + 4)
  local x = px + ox + core.readInteger(entry + 8)
  local y = py + oy + core.readInteger(entry + 12)
  local frame = core.readInteger(skipped.first + sheet * 4) + picture - 1
  if x >= 0 and x + (core.readSmallInteger(skipped.widths + frame * 16) & 0xFFFF) <= width then
    core.writeInteger(skipped.mode, 0)
    core.writeInteger(skipped.sheet, sheet)
    native.draw(native.screen, sheet, picture, x, y)
  end
end

---The icon sheet's pictures of `entry` ({ locked, available, won, hover }, each nil when left out or
---outside the sheet's `count` pictures).
local function picturesOf(trailName, index, entry, count)
  local pictures = {}
  for number, state in ipairs(STATES) do
    local value = entry["icon_" .. state]
    local picture = math.tointeger(value)
    if picture ~= nil and picture >= 0 and picture < count then
      pictures[number] = picture
    elseif value ~= nil and value ~= "" then
      log(WARNING, string.format("%s mission %d: icon %s %s is not a picture 0 to %d "
        .. "of the icon sheet; the game's marker stays", trailName, index, state, tostring(value), count - 1))
    end
  end
  return pictures
end

---Which doors have pictures and which are open (date and map); again at the next midnight.
local function refresh(trailName, door, now)
  -- without isdst, os.time works out daylight saving time for each midnight on its own
  local date = os.date("*t", now)
  door.day = os.time({ year = date.year, month = date.month, day = date.day, hour = 0 })
  door.nextDay = os.time({ year = date.year, month = date.month, day = date.day + 1, hour = 0 })
  door.list = {}
  local missions = memory.REGISTRY[trailName] or {}
  for index = 1, door.count do
    local entry = missions[index]
    local pictures = entry and picturesOf(trailName, index, entry, door.pictures) or {}
    -- the date and the map lock a door that draws its own available picture
    door.list[index] = { pictures = pictures, open = pictures[2] == nil or scenario.isOpen(entry) }
    if pictures[2] == nil and door.route ~= nil and door.route:needsPictures(index - 1) then
      log(WARNING, string.format("%s mission %d is off the trail's order and has no "
        .. "icon_available; it can't be played", trailName, index))
    end
  end
end

---Works out which doors are open and won, and writes the game's click and marker tables for them.
---True when mission `slot`'s position lies inside the 800 x 600 view.
local function inView(door, slot)
  return patches.inView({ x = core.readInteger(door.positions + slot * 8),
    y = core.readInteger(door.positions + slot * 8 + 4) })
end

local function update(door, furthest, skips)
  local r, reach = door.route, furthest
  for index = 1, door.count do
    local slot, item = index - 1, door.list[index]
    local pictures = item.pictures
    local inside = inView(door, slot)
    -- the game's markers follow its furthest mission: right for every mission without a route, and
    -- for the route's chain missions
    local gameDraws = r == nil or not r:needsPictures(slot)
    local open = slot <= furthest
    local skipped = skips & (1 << slot) ~= 0
    local won = slot < furthest and not skipped
    if not gameDraws then
      open, won = pictures[2] ~= nil and r:isOpen(slot), r:isPassed(slot) and not skipped
    end
    item.isOpen, item.won = open and item.open, won
    core.writeByte(door.locks + slot, item.isOpen and 0 or 1)
    -- a skipped mission keeps the game's chicken inside the view
    core.writeByte(door.hideWon + slot, (not inside or not skipped and (not gameDraws or pictures[3] ~= nil)) and 1 or 0)
    core.writeByte(door.hideNext + slot, (not gameDraws or not inside or pictures[2] ~= nil) and 1 or 0)
    item.inView = inside
    if item.isOpen and slot > reach then
      reach = slot
    end
  end
  if door.reach ~= nil then
    core.writeInteger(door.reach, reach)
  end
end

local function onRender(registers)
  if frameCallback ~= nil then
    frameCallback()
  end
  local trailName = memory.TRAIL_TYPES[registers.EDX]
  local door = trailName and doors[trailName]
  if door == nil then
    return registers
  end
  local furthest = core.readInteger(door.furthest)
  if door.gm < 0 then
    if door.seen ~= furthest then
      door.seen = furthest
      for slot = 0, door.count - 1 do
        local hide = inView(door, slot) and 0 or 1
        core.writeByte(door.hideWon + slot, hide)
        core.writeByte(door.hideNext + slot, hide)
      end
      if door.reach ~= nil then
        core.writeInteger(door.reach, furthest)
      end
    end
    local selected = core.readInteger(door.selected)
    core.writeByte(door.hideKnight, selected >= 0 and selected < door.count and not inView(door, selected) and 1 or 0)
    return registers
  end
  local now = os.time()
  local skips = 0
  for slot = 0, door.count - 1 do
    if core.readInteger(door.scores + slot * 4) == SKIPPED then
      skips = skips | (1 << slot)
    end
  end
  local version = door.route and door.route.version or 0
  local stale = door.nextDay == nil or now < door.day or now >= door.nextDay
  if stale then
    refresh(trailName, door, now)
  end
  if stale or door.seen ~= furthest or door.skips ~= skips or door.version ~= version then
    door.seen, door.skips, door.version = furthest, skips, version
    update(door, furthest, skips)
  end
  local selectedSlot = core.readInteger(door.selected)
  local selected = door.list[selectedSlot + 1]
  core.writeByte(door.hideKnight, selected ~= nil and (selected.pictures[2] ~= nil or not selected.inView) and 1 or 0)
  -- ECX / EAX: the view's origin on the screen
  local mouseX = core.readInteger(native.mouse.x) - registers.ECX
  local mouseY = core.readInteger(native.mouse.y) - registers.EAX
  local width = 2 * registers.ECX + 800
  local gm = door.small and door.smallGm or door.gm
  for index = 1, door.count do
    local slot, item = index - 1, door.list[index]
    local pictures = item.pictures
    local px = core.readInteger(door.positions + slot * 8)
    local py = core.readInteger(door.positions + slot * 8 + 4)
    -- a door is centred where the click test takes the mission
    local x = px + registers.ECX - PICTURE // 2
    local y = py + registers.EAX - PICTURE // 2
    local half = door.halves[index] or markers.HIT_HALF
    local hovered = item.isOpen and pictures[4] ~= nil
      and math.abs(mouseX - px) <= half and math.abs(mouseY - py) <= half
    -- the game's draw counts pictures from 1
    local picture = hovered and pictures[4] or item.isOpen and pictures[2] or not item.isOpen and pictures[1]
    -- the game's draw clips at the top and bottom of the screen, not at its left and right edges
    if x >= 0 and x + PICTURE <= width then
      if picture then
        native.draw(native.screen, gm, picture + 1, x, y)
      end
      if item.won and pictures[3] ~= nil then
        native.draw(native.screen, gm, pictures[3] + 1, x, y)
      end
    end
    -- the game draws the chicken of a skipped mission before its furthest one, but not outside the view
    if native.skipped and skips & (1 << slot) ~= 0 and not item.inView and slot < furthest and index < door.count then
      drawSkipped(slot, px, py, registers.ESI, registers.EDI, width)
    end
  end
  local icons = door.selectedIcons
  if icons and selected ~= nil and selected.pictures[2] ~= nil then
    local x = core.readInteger(door.positions + selectedSlot * 8) + registers.ECX - PICTURE // 2
    local y = core.readInteger(door.positions + selectedSlot * 8 + 4) + registers.EAX - PICTURE // 2
    if x >= 0 and x + PICTURE <= width then
      local picture = icons.pictures[math.floor(os.clock() / icons.frameTime) % #icons.pictures + 1]
      native.draw(native.screen, gm, picture + 1, x, y)
    end
  end
  return registers
end

---A reservation token and the sheet ({ id, pictures }) of `path`, a .gm1 file of the type of
---skirmish_trail_icons.gm1, or nil (logged).
local function reserveSheet(path)
  local bytes, reason = cst_io.readBytes(path)
  if bytes == nil then
    log(WARNING, string.format("cannot read the marker sheet %s: %s", path, tostring(reason)))
    return nil
  end
  local modifier = modules.gmResourceModifier
  local sheet = modifier:LoadGm1ResourceFromData(bytes)
  local token = sheet and modifier:ReserveGm(native.sheet, sheet.id) or -1
  if token < 0 then
    if sheet ~= nil then modifier:FreeGm1Resource(sheet.id) end
    log(WARNING, string.format("%s is not a .gm1 sheet; the game's markers stay", path))
    return nil
  end
  return token, sheet
end

---Reserves `sheetPath` (a .gm1 file of the type of skirmish_trail_icons.gm1) for `trailName`, which
---has `count` missions, and takes over its markers and clicks. With `r` (route.lua), the missions
---off the trail's order are drawn and clicked by their own state. `smallSheetPath` has the same
---pictures for screens smaller than the trail's background. `selected` ({ pictures, frameTime in
---milliseconds }) is the marker of the selected door. Call while extensions are enabled.
---True when the doors are taken over.
function markers.install(trailName, sheetPath, count, r, smallSheetPath, selected)
  local sites = SITES[trailName]
  local furthest, scores = siteOf(sites.furthest), siteOf(sites.scores)
  local hit, miss, nextRow = siteOf(sites.hit), siteOf(sites.miss), siteOf(sites.nextRow)
  local bound = r ~= nil and siteOf(sites.bound)
  if bound == nil then return end
  local positions = patches.positionTable(trailName)
  local flags, knights = {}, {}
  for index, offset in ipairs(sites.flags) do
    flags[index] = siteOf({ fn = "render", offset = offset, bytes = "E8 ? ? ? ?" })
    if flags[index] == nil then return end
  end
  for index, offset in ipairs(sites.knight) do
    knights[index] = siteOf({ fn = "render", offset = offset, bytes = "E8 ? ? ? ?" })
    if knights[index] == nil then return end
  end
  if furthest == nil or scores == nil or hit == nil or miss == nil or nextRow == nil or positions == nil
      or resolveNative() == nil then
    return
  end
  if core.readInteger(nextRow + 3) ~= positions + 4 then
    log(WARNING, "unexpected game code for the next mission's marker; door pictures are switched off")
    return
  end
  if bound and core.readInteger(bound + 2) ~= core.readInteger(furthest + 2) then
    log(WARNING, "unexpected game code for side missions; door pictures are switched off")
    return
  end
  local token, sheet = reserveSheet(sheetPath)
  if token == nil then return end
  local smallToken, smallSheet
  if smallSheetPath ~= nil then
    smallToken, smallSheet = reserveSheet(smallSheetPath)
    if smallSheet ~= nil and smallSheet.pictures ~= sheet.pictures then
      log(WARNING, string.format("%s has %d pictures, %s %d; small screens show the trail as large ones",
        smallSheetPath, smallSheet.pictures, sheetPath, sheet.pictures))
      smallToken = nil
    end
  end

  for _, picture in ipairs(selected and selected.pictures or {}) do
    if math.tointeger(picture) == nil or picture < 0 or picture >= sheet.pictures then
      log(WARNING, string.format("%s: selected_icons %s is not a picture 0 to %d of the icon sheet; "
        .. "the selected door's marker is off", trailName, tostring(picture), sheet.pictures - 1))
      selected = nil
      break
    end
  end

  local locks = core.allocate(patches.CAPACITY[trailName], true)
  local tables = { hideWon = core.allocate(patches.CAPACITY[trailName], true),
    hideNext = core.allocate(patches.CAPACITY[trailName], true), hideKnight = core.allocate(1, true) }
  local reach = bound and core.allocate(4, true)
  local hitSize = 6
  local selectedMission = core.readInteger(hit + 2)
  local patched = { { address = hit, size = hitSize } }
  if bound then
    table.insert(patched, { address = bound, size = 6 })
  end
  for _, flag in ipairs(flags) do
    table.insert(patched, { address = flag, size = 5 })
  end
  for _, knight in ipairs(knights) do
    table.insert(patched, { address = knight, size = 5 })
  end
  if not detoured then
    table.insert(patched, { address = native.render, size = RENDER_SIZE })
  end
  local ok, err = pcall(patches.guarded, patched, function()
    if not detoured then
      core.detourCode(onRender, native.render, RENDER_SIZE)
    end
    -- cmp byte [hide], 0 / je draw / ret: the game draws its marker only where hide is 0
    local function gate(call, operand, hide, argumentBytes)
      local target = (call + 5 + core.readInteger(call + 1)) & 0xFFFFFFFF
      local stub = core.allocateAssembly(MARKER_STUB:format(operand), {
        HIDE_TABLE = hide, DRAW_MARKER = target, ARGUMENT_BYTES = argumentBytes,
      })
      core.writeCodeInteger(call + 1, core.getRelativeAddress(call, stub, -5))
    end
    -- the game's marker of a mission's state only where the mission has no picture of its own for it
    for index, flag in ipairs(flags) do
      gate(flag, FLAG_ROWS[index] .. " + HIDE_TABLE", tables[FLAG_TABLES[index]], FLAG_ARGUMENT_BYTES[index])
    end
    -- the selected mission's marker only where that mission has no available picture
    for index, knight in ipairs(knights) do
      gate(knight, "HIDE_TABLE", tables.hideKnight, FLAG_ARGUMENT_BYTES[index])
    end
    core.insertCode(hit, hitSize, { core.AssemblyLambda(CLICK_STUB, {
      LOCK_TABLE = locks, MISS = miss, SELECTED_MISSION = selectedMission,
    }) })
    if bound then
      -- mov ebx, [reach]: the last mission that can be clicked, side missions included
      core.writeInteger(reach, core.readInteger(core.readInteger(furthest + 2)))
      core.writeCodeInteger(bound + 2, reach)
    end
  end)
  if not ok then
    log(WARNING, "door pictures are switched off: " .. tostring(err))
    return
  end
  detoured = true
  local door = {
    count = count, pictures = sheet.pictures, locks = locks, hideWon = tables.hideWon, hideNext = tables.hideNext,
    hideKnight = tables.hideKnight, selected = selectedMission, halves = {}, small = false,
    selectedIcons = selected and { pictures = selected.pictures, frameTime = selected.frameTime / 1000 },
    positions = positions, route = r, reach = reach or nil,
    furthest = core.readInteger(furthest + 2), scores = core.readInteger(scores + 3),
  }
  doors[trailName] = door
  -- the game loads its gm files before afterInit
  hooks.registerHookCallback("afterInit", function()
    local modifier = modules.gmResourceModifier
    door.gm = modifier:GetReservedGm(token)
    if door.gm < 0 then
      log(ERROR, "Trail door pictures are off. The graphics modifier did not load the sheet.")
      progress.withoutPictures(trailName, r)
    end
    door.smallGm = smallToken and modifier:GetReservedGm(smallToken) or -1
  end)
  log(INFO, string.format("%s door pictures from %s", trailName, sheetPath))
  return true
end

---Calls `callback` each time the trail screen is drawn; false when the draw's code is not found.
function markers.onFrame(callback)
  if not detoured then
    local render = patches.siteAddress(RENDER_SITE, "the trail screen's draw")
    if render == nil then return false end
    core.detourCode(onRender, render, RENDER_SIZE)
    detoured = true
  end
  frameCallback = callback
end

---True when `trailName`'s doors have their pictures for small screens.
function markers.hasSmallPictures(trailName)
  local door = doors[trailName]
  return door ~= nil and door.gm ~= nil and door.gm >= 0 and door.smallGm ~= nil and door.smallGm >= 0
end

---Shows `trailName`'s doors with the small screens' pictures or the large ones and takes each door
---within `halves[index]` pixels of its position (in the position table) for the mouse.
function markers.setGeometry(trailName, small, halves)
  local door = doors[trailName]
  if door == nil then return end
  door.small, door.halves, door.seen = small, halves, nil
end

return markers
