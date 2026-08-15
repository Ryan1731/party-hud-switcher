-- Standalone behaviour test: luajit outputs/party-hud-switcher/tests/party_hud_switcher_test.lua

local root = (arg and arg[1]) or "."
local calls = { draw = 0, setLevel = 0, sync = 0 }
local triggerState = { lefttrigger = false, righttrigger = false }

local function image(width, height)
  return {
    getDimensions = function() return width, height end,
    setFilter = function() end,
  }
end

package.preload["src.render.Assets"] = function()
  return {
    image = function() return image(56, 56) end,
    imageData = function()
      return {
        getDimensions = function() return 56, 56 end,
        getPixel = function(_, x, y)
          return 1, 1, 1, (x >= 8 and x <= 47 and y >= 7 and y <= 49) and 1 or 0
        end,
      }
    end,
  }
end
package.preload["src.render.Font"] = function()
  return {
    width = function(text) return #text * 8 end,
    draw = function() end,
  }
end
package.preload["src.render.Pipelines"] = function()
  return {
    setLevel = function(_, level) calls.setLevel = level end,
    syncOptions = function(options)
      calls.sync = calls.sync + 1
      options.pipelines.party_hud_switcher = calls.setLevel
    end,
  }
end

love = { graphics = {
  setColor = function() end,
  rectangle = function(mode, x, y, width, height)
    if mode == "line" then calls.borders = (calls.borders or 0) + 1 end
    if mode == "fill" and width == 142 and height == 20 then
      calls.fullLeadHpTrack = (calls.fullLeadHpTrack or 0) + 1
    end
  end,
  setLineWidth = function(width)
    if width == 2 then calls.doubleBorders = (calls.doubleBorders or 0) + 1 end
  end,
  polygon = function() end, draw = function() calls.draw = calls.draw + 1 end,
  newQuad = function(x, y, width, height, ...)
    if width < 96 and height < 96 then calls.tightQuads = (calls.tightQuads or 0) + 1 end
    return { x, y, width, height, ... }
  end, push = function() end, pop = function() end,
  setCanvas = function() end, translate = function() end,
  scale = function(x, y)
    if x == 1.25 and y == 1.25 then calls.enlargedText = (calls.enlargedText or 0) + 1 end
  end,
  newShader = function()
    calls.shaderCreates = (calls.shaderCreates or 0) + 1
    return {}
  end,
  setShader = function(shader)
    if shader then calls.shaderUses = (calls.shaderUses or 0) + 1 end
  end,
}, image = {
  newImageData = function()
    return {
      getDimensions = function() return 1536, 960 end,
      getPixel = function(_, x, y)
        local localX, localY = x % 96, y % 96
        return 1, 1, 1, (localX >= 20 and localX <= 60 and localY >= 17 and localY <= 67) and 1 or 0
      end,
    }
  end,
}, joystick = {
  getJoysticks = function()
    return {
      {
        isGamepad = function() return true end,
        isGamepadDown = function(_, button) return triggerState[button] end,
        getGamepadAxis = function() return 0 end,
      },
    }
  end,
} }

local options = {
  sprite_set = "gen2", visibility = "auto", hud_scale = "auto", frame_opacity = 70,
}
local listeners, hooks, pipeline = {}, {}, nil
local mod = {
  options = {
    define = function(_, schema) options.schema = schema end,
    get = function(_, key) return options[key] end,
  },
  content = { render_pipelines = {
    register = function(_, id, definition) pipeline = { id = id, definition = definition } end,
  } },
  events = { on = function(_, name, callback) listeners[name] = callback end },
  hooks = { wrap = function(_, name, callback) hooks[name] = callback end },
  assets = {
    image = function(_, _) return image(1536, 960) end,
    path = function(_, path) return path end,
  },
}

local entry = assert(loadfile(root .. "/main.lua"))()
entry(mod)
assert(pipeline and pipeline.id == "party_hud_switcher", "registers final present pipeline")
assert(#options.schema == 4, "exposes sprite, visibility, scale and opacity options")
local schema = {}
for _, definition in ipairs(options.schema) do schema[definition.key] = definition end
assert(schema.text_color == nil, "keeps every HUD string solid white instead of exposing a text-colour option")
assert(#schema.hud_scale.choices == 5, "offers 1x through 3x with 1.5x and 2.5x choices")
assert(schema.frame_opacity.default == 85, "defaults fresh installs to 85 percent panel opacity")

local overworld = { player = { inputLocked = false } }
local game = {
  data = { pokemon = {
    PIKACHU = { dex = 25, spriteFront = "pikachu.png" },
    BULBASAUR = { dex = 1, spriteFront = "bulbasaur.png" },
    CHARMANDER = { dex = 4, spriteFront = "charmander.png" },
  } },
  save = { options = {}, party = {
    { species = "PIKACHU", nickname = "PIKACHU", level = 20, hp = 30, stats = { hp = 40 } },
    { species = "BULBASAUR", nickname = "BULBASAUR", level = 18, hp = 24, stats = { hp = 35 } },
    { species = "CHARMANDER", nickname = "CHARMANDER", level = 16, hp = 12, stats = { hp = 30 } },
  } },
  overworld = overworld,
  stack = { top = function() return overworld end },
  input = { padBindings = {}, pressQueue = {} },
  writeOptions = function() calls.wrote = true end,
}

listeners["game.ready"]({ game = game })
assert(game.input.padBindings.x == nil and game.input.padBindings.y == nil,
  "does not bind or reserve either X or Y")
assert(calls.setLevel == 1 and calls.sync == 1 and calls.wrote, "first launch enables the pipeline")

triggerState.righttrigger = true
hooks["input.step"](function() calls.next = true end, game, 1 / 60)
assert(game.save.party[1].species == "BULBASAUR", "R2 moves next Pokemon into the true lead slot")
assert(game.save.party[3].species == "PIKACHU", "rotation preserves every party member")

hooks["input.step"](function() end, game, 1 / 60)
assert(game.save.party[1].species == "BULBASAUR", "a held R2 only changes lead once")
triggerState.righttrigger = false
hooks["input.step"](function() end, game, 1 / 60)
triggerState.lefttrigger = true
hooks["input.step"](function() end, game, 1 / 60)
assert(game.save.party[1].species == "PIKACHU", "L2 moves previous Pokemon into the true lead slot")

local canvas = image(1080, 2160)
assert(pipeline.definition.present(canvas, { width = 1080, height = 2160 }) == canvas,
  "final pass returns the completed window canvas")
assert(calls.draw > 0, "draws sprite art in the final pass")
assert((calls.tightQuads or 0) >= 3,
  "tightly crops the lead and every present lower-row portrait before drawing")
assert((calls.borders or 0) >= 6, "draws container borders for the lead panel and each party card")
assert((calls.doubleBorders or 0) >= 6, "draws two-native-pixel container borders")
assert((calls.shaderCreates or 0) == 1 and (calls.shaderUses or 0) >= 4,
  "uses one cached white-glyph shader for every HUD text string")
assert((calls.enlargedText or 0) >= 4, "renders every lead HUD string at the larger text scale")
assert(not calls.fullLeadHpTrack, "does not draw a black full-size inset around the lead HP fill")

game.stack.top = function() return { isOpaque = true } end
triggerState.lefttrigger = false
triggerState.righttrigger = true
hooks["input.step"](function() end, game, 1 / 60)
assert(game.save.party[1].species == "PIKACHU", "does not switch the lead in menus")

print("party_hud_switcher: ok")
