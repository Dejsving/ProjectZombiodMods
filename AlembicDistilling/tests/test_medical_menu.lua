RecipeCodeOnTest, RecipeCodeOnCreate = {}, {}
Perks = { Cooking = "Cooking" }
Fluid = { Get = function(name) return { name = name } end }
function instanceof(object, kind) return object.kind == kind end
function addXp(character, perk, amount) character.xp = (character.xp or 0) + amount end
function getText(key) return key end
function getDebug() return false end
function isClient() return true end

local callbacks = {}
Events = setmetatable({}, { __index = function(self, name)
    local event = { Add = function(callback) callbacks[name] = callback end }
    rawset(self, name, event)
    return event
end })
package.preload["TimedActions/ISBaseTimedAction"] = function() end
package.preload["AlembicCoolingMenu"] = function() return { addOption = function() end } end
ISBaseTimedAction = {
    derive = function(self) return setmetatable({}, { __index = self }) end,
    new = function(self, character) return setmetatable({ character = character }, { __index = self }) end,
    perform = function() end,
}

--- Создаёт контекстное меню с доступом к его пунктам.
local function menu()
    return {
        options = {},
        addOption = function(self, name, target, callback, ...)
            local option = { name = name, target = target, callback = callback, args = { ... } }
            self.options[#self.options + 1] = option
            return option
        end,
        addSubMenu = function(self, option, submenu) option.submenu = submenu end,
        getOptionFromName = function(self, name)
            for _, option in ipairs(self.options) do if option.name == name then return option end end
        end,
        removeOptionByName = function() end,
    }
end
ISContextMenu = { getNew = menu }
ISWorldObjectContextMenu = {
    getMoveableDisplayName = function() end,
    addToolTip = function() return {} end,
}
ISCampingMenu = {
    timeString = function() return "30" end,
    getNearbyFuelInfo = function() return {} end,
    doAddFuelOption = function() end,
    doLightFireOption = function() end,
}
ISBBQMenu = {}
campingText = { putOutCampfire = "extinguish" }
ArrayList = { new = function() return {} end }
FluidUtil = { getAmountFormatted = function(value) return tostring(value) end }
luautils = { walkAdjObject = function() return true end }
local queued
ISTimedActionQueue = { add = function(action) queued = action end }

--- Создаёт контейнер с чистой жидкостью.
local function tank(capacity, amount, name)
    local c = { capacity = capacity, amount = amount, name = name }
    function c:getCapacity() return self.capacity end
    function c:getAmount() return self.amount end
    function c:getFreeCapacity() return self.capacity - self.amount end
    function c:isEmpty() return self.amount == 0 end
    function c:getPrimaryFluid()
        return {
            getFluidTypeString = function() return self.name end,
            getProperties = function() return { getAlcohol = function() return 0.4 end } end,
        }
    end
    function c:isPureFluid() return true end
    function c:Empty() self.amount = 0 end
    function c:addFluid(fluid, value) self.name = fluid.name; self.amount = self.amount + value end
    return c
end
local source, destination = tank(10, 1, "Vodka"), tank(2, 0, "RubbingAlcohol")
local receiver = {
    getFluidContainer = function() return destination end,
    getID = function() return 42 end,
    getDisplayName = function() return "container" end,
    canStoreWater = function() return false end,
    setJobDelta = function() end,
    syncItemFields = function() end,
}
local inventory = {
    getAllEvalRecurse = function(self, predicate)
        local found = predicate(receiver)
        return { size = function() return found and 1 or 0 end, get = function() return receiver end }
    end,
    getItemWithIDRecursiv = function(self, id) if id == 42 then return receiver end end,
}
local player = {
    level = 5,
    getPerkLevel = function(self) return self.level end,
    getInventory = function() return inventory end,
    isTimedActionInstant = function() return false end,
    getX = function() return 0.5 end,
    getY = function() return 0.5 end,
    getZ = function() return 0 end,
    getOnlineID = function() return 1 end,
}
function getSpecificPlayer() return player end
local station = {
    kind = "IsoFireplace",
    getMasterObject = function(self) return self end,
    getSprite = function() return { getName = function() return "Alembic_Bucket_0" end } end,
    getFluidContainer = function() return source end,
    getModData = function() return {} end,
    getTileName = function() end,
    getName = function() end,
    getFluidUiName = function() end,
    isLit = function() return true end,
    isSmouldering = function() return false end,
    getFuelAmount = function() return 30 end,
    getObjectIndex = function() return 0 end,
    getX = function() return 0 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    sync = function() end,
}
local objects = { size = function() return 1 end, get = function() return station end }
function getCell() return { getGridSquare = function() return { getObjects = function() return objects end } end } end
local rejected = 0
function sendServerCommand() rejected = rejected + 1 end
local command
function sendClientCommandV(character, module, action, ...)
    local args = { ... }
    command = { module = module, action = action, args = {} }
    for i = 1, #args, 2 do command.args[args[i]] = args[i + 1] end
end

dofile("AlembicDistilling\\42\\media\\lua\\shared\\AlembicDistillingShared.lua")
dofile("AlembicDistilling\\42\\media\\lua\\client\\AlembicDistillingClient.lua")
dofile("AlembicDistilling\\42\\media\\lua\\server\\AlembicDistillingServer.lua")

--- Возвращает пункт перегонки медицинского спирта для текущего состояния.
local function medicalOption()
    local context = menu()
    callbacks.OnFillWorldObjectContextMenu(0, context, { station })
    return context.options[1].submenu:getOptionFromName("IGUI_AlembicDistilling_StartMedical")
end
player.level = 4
assert(medicalOption().notAvailable)
player.level = 5
local option = medicalOption()
assert(not option.notAvailable and option.submenu and #option.submenu.options == 1)
local choose = option.submenu.options[1]
choose.callback(choose.target, table.unpack(choose.args))
assert(queued and queued.output == "RubbingAlcohol" and queued:isValid())
queued:perform()
assert(command.module == "AlembicDistilling" and command.action == "distillStation")
assert(command.args.output == "RubbingAlcohol")
player.level = 4
callbacks.OnClientCommand(command.module, command.action, player, command.args)
assert(rejected == 1 and source.amount == 1 and destination.amount == 0)
player.level = 5
callbacks.OnClientCommand(command.module, command.action, player, command.args)
assert(source.amount == 0 and destination.name == "RubbingAlcohol")
assert(math.abs(destination.amount - 0.28) < 0.000001)
print("medical menu and server validation tests passed")
