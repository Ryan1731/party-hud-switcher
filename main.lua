-- Party HUD Switcher 1.0.3
--
-- Android Gen1Recomp 0.1.62 has no render.hud callback.  Its present
-- pipeline receives the already-composited real window canvas, which is the
-- correct place to place a screen-corner HUD outside the centred 160x144
-- Game Boy viewport.

local Assets = require("src.render.Assets")
local Font = require("src.render.Font")
local Pipelines = require("src.render.Pipelines")

local PIPELINE_ID = "party_hud_switcher"
local WILDS_MOD_ID = "overworld_wild_spawns"
local LEFT_TRIGGER = "lefttrigger"
local RIGHT_TRIGGER = "righttrigger"
local TRIGGER_ON = 0.5

local CELL = 96
local ATLAS_COLS = 16
-- The final pass receives real-window pixels rather than the centred Game Boy
-- canvas.  This compact design deliberately leaves a broad reading area beside
-- the lead portrait instead of turning the portrait into its own framed card.
local HUD_W, HUD_H = 256, 124
local MARGIN = 6
local PANEL_BORDER = 4
-- Scale the original 8px Pokémon Red glyphs to a more readable 10px HUD size.
local TEXT_SCALE = 1.25

local COLORS = {
  black = { 0, 0, 0 },
  ink = { 32, 40, 40 },
  shade = { 112, 128, 112 },
  paper = { 232, 240, 232 },
  white = { 255, 255, 255 },
  cream = { 235, 235, 219 },
  green = { 56, 176, 72 },
  yellow = { 232, 184, 48 },
  red = { 216, 72, 64 },
}

local state = {
  game = nil,
  atlasImages = {},
  atlasQuads = {},
  atlasData = {},
  atlasBounds = {},
  romImages = {},
  romBounds = {},
  whiteTextShader = nil,
  whiteTextShaderUnavailable = false,
  triggerHeld = { [LEFT_TRIGGER] = false, [RIGHT_TRIGGER] = false },
}

local WHITE_TEXT_SHADER = [[
  vec4 effect(vec4 color, Image texture, vec2 tc, vec2 sc) {
    vec4 pixel = Texel(texture, tc);
    return vec4(1.0, 1.0, 1.0, pixel.a) * color;
  }
]]

local function color(c, alpha)
  love.graphics.setColor(c[1] / 255, c[2] / 255, c[3] / 255, alpha or 1)
end

local function whiteTextShader()
  if state.whiteTextShader then return state.whiteTextShader end
  if state.whiteTextShaderUnavailable then return nil end
  if not (love.graphics.newShader and love.graphics.setShader) then
    state.whiteTextShaderUnavailable = true
    return nil
  end
  local ok, shader = pcall(love.graphics.newShader, WHITE_TEXT_SHADER)
  if ok and shader then
    state.whiteTextShader = shader
  else
    state.whiteTextShaderUnavailable = true
  end
  return state.whiteTextShader
end

-- Font sheet glyphs are black source pixels, so normal tinting cannot make
-- them white.  This shader preserves alpha while replacing their RGB values;
-- every HUD string uses it and remains fully opaque above the panel fill.
local function drawText(text, x, y)
  local shader = whiteTextShader()
  love.graphics.push()
  love.graphics.translate(math.floor(x), math.floor(y))
  love.graphics.scale(TEXT_SCALE, TEXT_SCALE)
  color(COLORS.white)
  if shader then love.graphics.setShader(shader) end
  Font.draw(text, 0, 0)
  if shader then love.graphics.setShader() end
  love.graphics.pop()
end

local function clamp(value, low, high)
  return math.max(low, math.min(high, value))
end

local function maxHp(mon)
  return math.max(1, tonumber(mon and mon.stats and mon.stats.hp) or 1)
end

local function hpRatio(mon)
  return clamp((tonumber(mon and mon.hp) or 0) / maxHp(mon), 0, 1)
end

local function hpColor(mon)
  local ratio = hpRatio(mon)
  if ratio > 0.5 then return COLORS.green end
  if ratio > 0.2 then return COLORS.yellow end
  return COLORS.red
end

local function displayName(mon, def)
  local name = mon and (mon.nickname or mon.species) or (def and def.name) or "POKEMON"
  return tostring(name):upper():gsub("_", "-")
end

local function truncate(text, width)
  if Font.width(text) <= width then return text end
  local suffix = "..."
  local clipped = text
  while #clipped > 0 and Font.width(clipped .. suffix) > width do
    clipped = clipped:sub(1, -2)
  end
  return clipped == "" and suffix or clipped .. suffix
end

local function option(mod, key, fallback)
  local value = mod.options:get(key)
  return value == nil and fallback or value
end

local function atlasPath(style)
  return "assets/sprites/" .. style .. ".png"
end

local function atlasImage(mod, style)
  if style == "gen1" then return nil end
  if state.atlasImages[style] ~= nil then return state.atlasImages[style] or nil end
  local ok, image = pcall(mod.assets.image, mod.assets, atlasPath(style))
  if ok and image then
    image:setFilter("nearest", "nearest")
    state.atlasImages[style] = image
  else
    state.atlasImages[style] = false
  end
  return state.atlasImages[style] or nil
end

local function opaqueBounds(data, left, top, width, height)
  local minX, minY = left + width, top + height
  local maxX, maxY = -1, -1
  for py = top, top + height - 1 do
    for px = left, left + width - 1 do
      local _, _, _, alpha = data:getPixel(px, py)
      if alpha and alpha > 0 then
        minX, minY = math.min(minX, px), math.min(minY, py)
        maxX, maxY = math.max(maxX, px), math.max(maxY, py)
      end
    end
  end
  if maxX < minX or maxY < minY then return nil end
  return { x = minX, y = minY, width = maxX - minX + 1, height = maxY - minY + 1 }
end

local function atlasData(mod, style)
  if state.atlasData[style] ~= nil then return state.atlasData[style] or nil end
  if not (love.image and love.image.newImageData and mod.assets and mod.assets.path) then
    state.atlasData[style] = false
    return nil
  end
  local ok, data = pcall(love.image.newImageData, mod.assets:path(atlasPath(style)))
  state.atlasData[style] = ok and data or false
  return state.atlasData[style] or nil
end

-- Atlas art is scanned once on first use and cached.  The runtime then draws
-- only its actual non-transparent bounds, removing the blank padding included
-- in the historical sprite sheets for both lead and party-row portraits.
local function atlasBounds(mod, style, dex)
  state.atlasBounds[style] = state.atlasBounds[style] or {}
  local cached = state.atlasBounds[style][dex]
  if cached then return cached end
  local index = dex - 1
  local left = (index % ATLAS_COLS) * CELL
  local top = math.floor(index / ATLAS_COLS) * CELL
  local bounds = nil
  local data = atlasData(mod, style)
  if data then bounds = opaqueBounds(data, left, top, CELL, CELL) end
  -- Graceful fallback for environments that cannot expose ImageData.
  bounds = bounds or { x = left, y = top, width = CELL, height = CELL }
  state.atlasBounds[style][dex] = bounds
  return bounds
end

local function atlasQuad(style, dex, image, bounds)
  state.atlasQuads[style] = state.atlasQuads[style] or {}
  local cached = state.atlasQuads[style][dex]
  if cached then return cached end
  local quad = love.graphics.newQuad(bounds.x, bounds.y, bounds.width, bounds.height,
    image:getDimensions())
  state.atlasQuads[style][dex] = quad
  return quad
end

local function romImage(def)
  local path = def and def.spriteFront
  if not path then return nil end
  if state.romImages[path] ~= nil then return state.romImages[path] or nil end
  local ok, image = pcall(Assets.image, path)
  if ok and image then
    image:setFilter("nearest", "nearest")
    state.romImages[path] = image
  else
    state.romImages[path] = false
  end
  return state.romImages[path] or nil
end

local function romBounds(def, image)
  local path = def and def.spriteFront
  if not path then return nil end
  if state.romBounds[path] ~= nil then return state.romBounds[path] or nil end
  local bounds = nil
  if Assets.imageData then
    local ok, data = pcall(Assets.imageData, path)
    if ok and data then
      local width, height = data:getDimensions()
      bounds = opaqueBounds(data, 0, 0, width, height)
    end
  end
  if not bounds then
    local width, height = image:getDimensions()
    bounds = { x = 0, y = 0, width = width, height = height }
  end
  state.romBounds[path] = bounds
  return bounds
end

local function drawSprite(mod, mon, def, style, x, y, width, height)
  local dex = tonumber(def and def.dex)
  local atlas = dex and atlasImage(mod, style)
  color(COLORS.white)
  if atlas then
    local bounds = atlasBounds(mod, style, dex)
    local scale = math.min(width / bounds.width, height / bounds.height)
    local drawW, drawH = bounds.width * scale, bounds.height * scale
    love.graphics.draw(atlas, atlasQuad(style, dex, atlas, bounds),
      math.floor(x + (width - drawW) / 2), math.floor(y + (height - drawH) / 2),
      0, scale, scale)
    return
  end

  local image = romImage(def)
  if image then
    local bounds = romBounds(def, image)
    local scale = math.min(width / bounds.width, height / bounds.height)
    local drawW, drawH = bounds.width * scale, bounds.height * scale
    local quad = love.graphics.newQuad(bounds.x, bounds.y, bounds.width, bounds.height,
      image:getDimensions())
    love.graphics.draw(image, quad, math.floor(x + (width - drawW) / 2),
      math.floor(y + (height - drawH) / 2), 0, scale, scale)
    return
  end

  drawText("?", x + math.floor((width - 8 * TEXT_SCALE) / 2),
    y + math.floor((height - 8 * TEXT_SCALE) / 2))
end

local function drawHpBar(mon, x, y, width, height)
  local fill = math.floor(width * hpRatio(mon))
  if fill > 0 then
    color(hpColor(mon))
    love.graphics.rectangle("fill", x, y, math.max(1, fill), height)
  end
end

local function overworldActive(game)
  local party = game and game.save and game.save.party
  local overworld = game and game.overworld
  if not (party and party[1] and overworld and game.stack) then return false end
  if game.stack:top() ~= overworld then return false end
  if overworld.engaging then return false end
  return not (overworld.player and overworld.player.inputLocked)
end

local function shouldShow(mod, game)
  if not (game and game.save and game.save.party and game.save.party[1]) then return false end
  if option(mod, "visibility", "auto") == "always" then return true end
  return overworldActive(game)
end

-- Wilds of Kanto intentionally keeps its follower selection by Pokémon
-- identity, rather than tying it to party slot one.  When this HUD rotates
-- the actual party, ask Wilds' public selection API to adopt the new lead
-- too.  The lookup stays optional so Party HUD Switcher remains standalone.
local function syncWildsFollower(mod, game)
  if not (mod and type(mod.find) == "function") then return false end
  local found, wilds = pcall(mod.find, mod, WILDS_MOD_ID)
  local exports = found and wilds and wilds.exports
  local selectFollower = exports and exports.selectFollower
  local lead = game and game.save and game.save.party and game.save.party[1]
  if type(selectFollower) ~= "function" or not lead then return false end

  -- Wilds validates its own allowed selection and performs its immediate
  -- trailer/entity sync. Quiet mode avoids a duplicate
  -- follower confirmation text box after a controller switch.
  local called, selected = pcall(selectFollower, lead, game, true)
  return called and selected == true
end

local function rotateLead(mod, game, direction)
  local party = game and game.save and game.save.party
  if not party or #party < 2 then return false end
  if direction > 0 then
    table.insert(party, table.remove(party, 1))
  else
    table.insert(party, 1, table.remove(party))
  end
  -- The native party screen records this cursor position.  The new lead is
  -- always slot one, so leaving it there is also the expected menu result.
  game.partyMenuSavedIndex = 1
  syncWildsFollower(mod, game)
  return true
end

local function gamepadTriggerHeld(joystick, button)
  if not joystick or not joystick.isGamepad then return false end
  local recognized, isGamepad = pcall(joystick.isGamepad, joystick)
  if not (recognized and isGamepad) then return false end

  -- L2/R2 arrive as lefttrigger/righttrigger on Gen1Recomp's recognised
  -- controller path.  Polling their physical state does not alter face-button
  -- bindings.
  if joystick.isGamepadDown then
    local ok, down = pcall(joystick.isGamepadDown, joystick, button)
    if ok and down then return true end
  end
  if joystick.getGamepadAxis then
    local axis = button == LEFT_TRIGGER and "triggerleft" or "triggerright"
    local ok, value = pcall(joystick.getGamepadAxis, joystick, axis)
    if ok and type(value) == "number" and value >= TRIGGER_ON then return true end
  end
  return false
end

local function pollPartyTriggers(mod, game)
  local joystickApi = love.joystick
  if not (joystickApi and joystickApi.getJoysticks) then return end
  local ok, joysticks = pcall(joystickApi.getJoysticks)
  if not ok or type(joysticks) ~= "table" then return end

  local leftHeld, rightHeld = false, false
  for _, joystick in ipairs(joysticks) do
    leftHeld = leftHeld or gamepadTriggerHeld(joystick, LEFT_TRIGGER)
    rightHeld = rightHeld or gamepadTriggerHeld(joystick, RIGHT_TRIGGER)
  end

  local function handle(button, held, direction)
    if held and not state.triggerHeld[button] then
      state.triggerHeld[button] = true
      if overworldActive(game) then rotateLead(mod, game, direction) end
    elseif not held then
      state.triggerHeld[button] = false
    end
  end
  handle(LEFT_TRIGGER, leftHeld, -1)
  handle(RIGHT_TRIGGER, rightHeld, 1)
end

local function scaleFor(mod, width, height)
  local chosen = option(mod, "hud_scale", "auto")
  local requested = ({
    small = 1, one_point_five = 1.5, auto = 2,
    two_point_five = 2.5, large = 3,
  })[chosen] or 2
  local allowed = math.min((width - MARGIN * 2) / HUD_W,
    (height - MARGIN * 2) / HUD_H)
  return math.max(1, math.min(requested, math.max(1, allowed)))
end

local function frameOpacity(mod)
  return clamp((tonumber(option(mod, "frame_opacity", 85)) or 85) / 100, 0.25, 1)
end

local function drawPanel(x, y, width, height, alpha)
  color(COLORS.black, 0.86 * alpha)
  love.graphics.rectangle("fill", x, y, width, height)
  -- Four crisp native pixels of cream.  The half-stroke inset keeps the
  -- doubled border completely inside each panel at every HUD scale.
  color(COLORS.cream, 0.95 * alpha)
  love.graphics.setLineWidth(PANEL_BORDER)
  local inset = PANEL_BORDER / 2
  love.graphics.rectangle("line", x + inset, y + inset,
    width - PANEL_BORDER, height - PANEL_BORDER)
end

local function drawLead(mod, game, party, style)
  local lead = party[1]
  local def = game.data and game.data.pokemon and game.data.pokemon[lead.species] or {}
  local alpha = frameOpacity(mod)
  drawPanel(6, 0, 250, 74, alpha)
  -- Keep the cropped lead portrait one native pixel clear of the thicker
  -- cream edge without introducing a portrait background or card.
  drawSprite(mod, lead, def, style, 12, 7, 54, 60)

  local level = "Lv. " .. tostring(lead.level or "?")
  local levelWidth = Font.width(level) * TEXT_SCALE
  local nameAvailable = (166 - levelWidth - 4) / TEXT_SCALE
  drawText(truncate(displayName(lead, def), nameAvailable), 78, 14)
  drawText(level, 244 - levelWidth, 14)
  drawText("HP", 78, 45)
  drawHpBar(lead, 102, 41, 142, 20)
  local hpText = ('%d/%d'):format(math.max(0, tonumber(lead.hp) or 0), maxHp(lead))
  local hpWidth = Font.width(hpText) * TEXT_SCALE
  drawText(hpText, 102 + math.floor((142 - hpWidth) / 2), 46)
end

local function drawPartyRow(mod, game, party, style)
  local alpha = frameOpacity(mod)
  -- Arrows deliberately use the exact same black and alpha as the card fills.
  color(COLORS.black, alpha)
  love.graphics.polygon("fill", 2, 99, 8, 93, 8, 105)
  love.graphics.polygon("fill", 260, 99, 254, 93, 254, 105)
  for index = 2, 6 do
    local x = 12 + (index - 2) * 49
    local mon = party[index]
    drawPanel(x, 80, 44, 40, alpha)
    if mon then
      local def = game.data and game.data.pokemon and game.data.pokemon[mon.species] or {}
      -- The compact cards retain a one-native-pixel breathing room inside
      -- their four-pixel border, so portraits and HP bars never cover it.
      drawSprite(mod, mon, def, style, x + 5, 85, 34, 21)
      drawHpBar(mon, x + 5, 110, 34, 4)
    end
  end
end

local function present(mod, canvas, ctx)
  local game = state.game
  if not shouldShow(mod, game) then return canvas end
  local width, height = canvas:getDimensions()
  local scale = scaleFor(mod, width, height)
  local x = MARGIN
  local y = height - HUD_H * scale - MARGIN
  local style = option(mod, "sprite_set", "gen1")

  love.graphics.push("all")
  love.graphics.setCanvas(canvas)
  love.graphics.translate(math.floor(x), math.floor(y))
  love.graphics.scale(scale, scale)
  drawLead(mod, game, game.save.party, style)
  drawPartyRow(mod, game, game.save.party, style)
  love.graphics.pop()
  return canvas
end

return function(mod)
  mod.options:define({
    {
      key = "sprite_set", label = "SPRITE SET", type = "choice", default = "gen1",
      choices = {
        { "GEN 1 RED", "gen1" }, { "GEN 2 CRYSTAL", "gen2" },
        { "GEN 3 EMERALD", "gen3" }, { "GEN 4 PLATINUM", "gen4" },
        { "GEN 5 BLACK/WHITE", "gen5" },
      },
    },
    {
      key = "visibility", label = "HUD VIEW", type = "choice", default = "auto",
      choices = { { "AUTO", "auto" }, { "ALWAYS", "always" } },
    },
    {
      key = "hud_scale", label = "HUD SCALE", type = "choice", default = "auto",
      choices = {
        { "1X", "small" }, { "1.5X", "one_point_five" }, { "AUTO (2X)", "auto" },
        { "2.5X", "two_point_five" }, { "3X", "large" },
      },
    },
    {
      -- Keep the key stable so an existing install preserves its chosen value,
      -- while presenting the renamed panel-opacity control to players.
      key = "frame_opacity", label = "PANEL OPACITY", type = "number", default = 85,
      min = 25, max = 100, step = 5,
    },
  })

  mod.content.render_pipelines:register(PIPELINE_ID, {
    label = "PARTY HUD",
    levels = { "OFF", "ON" },
    -- Present passes execute high-to-low.  A low priority means any existing
    -- screen treatment runs first, then this HUD lands on the literal final
    -- window canvas.
    priority = -100,
    present = function(canvas, ctx) return present(mod, canvas, ctx) end,
  })

  mod.events:on("game.ready", function(payload)
    local game = payload and payload.game
    state.game = game
    state.triggerHeld[LEFT_TRIGGER] = false
    state.triggerHeld[RIGHT_TRIGGER] = false
    local options = game and game.save and game.save.options
    if options then
      options.pipelines = options.pipelines or {}
      -- First install defaults to visible.  A later explicit OFF is respected.
      if options.pipelines[PIPELINE_ID] == nil then
        Pipelines.setLevel(PIPELINE_ID, 1)
        Pipelines.syncOptions(options)
        if game.writeOptions then game:writeOptions() end
      end
    end
  end)

  mod.hooks:wrap("input.step", function(next, game, dt)
    pollPartyTriggers(mod, game)
    return next(game, dt)
  end, 100)
end
