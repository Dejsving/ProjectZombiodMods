RecipeCodeOnTest, RecipeCodeOnCreate = {}, {}
Perks = { Cooking = "Cooking" }
Fluid = { Get = function(name) return { name = name } end }
function instanceof(object, kind) return object.kind == kind end
function addXp(character, perk, amount) character.xp = (character.xp or 0) + amount end
function getText(key, value) return value and key .. ":" .. value or key end
function getSprite(name) return { getName = function() return name end } end
function getDebug() return false end
local multiplayer = true
function isClient() return multiplayer end

local callbacks = {}
Events = setmetatable({}, { __index = function(self, name)
    local event = { Add = function(callback) callbacks[name] = callback end }
    rawset(self, name, event)
    return event
end })
package.preload["TimedActions/ISBaseTimedAction"] = function() end
package.preload["AlembicCoolingMenu"] = function()
    return { addOption = function(menu) menu:addOption("cooling") end }
end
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
local transferPlayer, transferContainer
ISWorldObjectContextMenu = {
    getMoveableDisplayName = function() end,
    addToolTip = function() return {} end,
    onFluidTransfer = function(player, container) transferPlayer, transferContainer = player, container end,
    fetchVars = { fluidcontainer = {} },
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
    function c:getContainerName() return self.containerName end
    function c:getAmount() return self.amount end
    function c:getFreeCapacity() return self.capacity - self.amount end
    function c:isEmpty() return self.amount == 0 end
    function c:getPrimaryFluid()
        return {
            getFluidTypeString = function() return self.name end,
            getProperties = function()
                return { getAlcohol = function() return self.strength or (self.name == "Wine" and 0.12 or 0.4) end }
            end,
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
    sprite = "Alembic_Bucket_0",
    getMasterObject = function() return nil end,
    getSprite = function(self) return { getName = function() return self.sprite end } end,
    getSpriteName = function(self) return self.sprite or nil end,
    setSprite = function(self, sprite) self.sprite = sprite:getName() end,
    getFluidContainer = function() return source end,
    getModData = function() return {} end,
    getTileName = function() end,
    getName = function() end,
    setName = function(self, name) self.name = name end,
    getFluidUiName = function() end,
    isLit = function() return true end,
    isSmouldering = function() return false end,
    hasFuel = function() return true end,
    getFuelAmount = function() return 30 end,
    getObjectIndex = function() return 0 end,
    getX = function() return 0 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    transmitModData = function() end,
    sync = function() end,
    sendSyncEntity = function(self) self.entitySynced = true end,
}
local targetStation = station
local objects = { size = function() return 1 end, get = function() return targetStation end }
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

--- Возвращает общий пункт перегонки для текущего состояния.
local function medicalOption()
    local context = menu()
    callbacks.OnFillWorldObjectContextMenu(0, context, { station })
    assert(context.options[1].name == "IGUI_AlembicDistilling_StationaryName")
    local submenu = context.options[1].submenu
    local count = 0
    for _, entry in ipairs(submenu.options) do
        if entry.name == "IGUI_AlembicDistilling_Start" then count = count + 1 end
        assert(entry.name ~= "IGUI_AlembicDistilling_StartMedical")
    end
    assert(count == 1)
    return submenu:getOptionFromName("IGUI_AlembicDistilling_Start")
end
player.level = 4
local disabled = medicalOption()
assert(disabled.notAvailable)
assert(disabled.toolTip.description:find("IGUI_AlembicDistilling_ResultMedical", 1, true))
assert(disabled.toolTip.description:find("IGUI_AlembicDistilling_MedicalRequirements", 1, true))
player.level = 5
local option = medicalOption()
assert(not option.notAvailable and not option.submenu)
assert(option.toolTip.description == "IGUI_AlembicDistilling_ResultMedical")
option.callback(option.target, table.unpack(option.args))
assert(queued and queued.output == "RubbingAlcohol" and queued:isValid())
queued:perform()
assert(command.module == "AlembicDistilling" and command.action == "distillStation")
assert(command.args.output == "RubbingAlcohol" and command.args.receiverId == nil)
command.args.output = "Vodka"
callbacks.OnClientCommand(command.module, command.action, player, command.args)
assert(rejected == 1 and source.amount == 1)
command.args.output = "RubbingAlcohol"
player.level = 4
callbacks.OnClientCommand(command.module, command.action, player, command.args)
assert(rejected == 2 and source.amount == 1 and destination.amount == 0)
player.level = 5
callbacks.OnClientCommand(command.module, command.action, player, command.args)
assert(source.name == "RubbingAlcohol" and station.entitySynced and destination.amount == 0)
assert(math.abs(source.amount - 0.28) < 0.000001)
source.name, source.amount = "Wine", 1
destination.amount, destination.name = 0, "Vodka"
player.level = 0
local vodkaOption = medicalOption()
assert(not vodkaOption.notAvailable and vodkaOption.toolTip.description == "IGUI_AlembicDistilling_ResultVodka")
vodkaOption.callback(vodkaOption.target, table.unpack(vodkaOption.args))
assert(queued.output == "Vodka" and queued:isValid())
source.name = "Vodka"
assert(not queued:isValid())

local barrel = setmetatable({ sprite = "Alembic_Barrel_0" }, { __index = station })
assert(AlembicDistilling.isStationaryDistillery(barrel))
assert(AlembicDistilling.isBarrelDistillery(barrel))
callbacks.OnPreFillWorldObjectContextMenu(0, menu(), { barrel })
assert(barrel.name == "IGUI_AlembicDistilling_BarrelName")
local combined = menu()
callbacks.OnFillWorldObjectContextMenu(0, combined, { barrel, station, barrel })
assert(#combined.options == 2)
assert(combined.options[1].name == "IGUI_AlembicDistilling_BarrelName")
assert(combined.options[2].name == "IGUI_AlembicDistilling_StationaryName")
assert(combined.options[1].submenu:getOptionFromName("cooling"))
assert(not combined.options[2].submenu:getOptionFromName("cooling"))
for _, root in ipairs(combined.options) do
    local liquid = root.submenu:getOptionFromName("ContextMenu_AlembicDistilling_Liquid")
    local transfer = liquid.submenu:getOptionFromName("Fluid_Transfer_Fluids")
    transfer.callback(transfer.target, table.unpack(transfer.args))
    assert(transferPlayer == 0 and transferContainer == source)
end

local barrelTank = tank(100, 0, "Water")
barrelTank.containerName = "BarrelDistillationApparatus"
local damagedBarrel = setmetatable({
    sprite = false,
    getSprite = function(self) return self.sprite and station.getSprite(self) end,
    getFluidContainer = function() return barrelTank end,
}, { __index = station })
assert(AlembicDistilling.isStationaryDistillery(damagedBarrel))
assert(AlembicDistilling.isBarrelDistillery(damagedBarrel))
local damagedBucket = setmetatable({
    sprite = false,
    getSprite = function(self) return self.sprite and station.getSprite(self) end,
    getModData = function() return { alembicDistillingStation = true } end,
}, { __index = station })
local otherTank = tank(100, 0, "Water")
otherTank.containerName = "UnrelatedContainer"
local unrelated = setmetatable({
    sprite = false,
    getSprite = function(self) return self.sprite and station.getSprite(self) end,
    getFluidContainer = function() return otherTank end,
}, { __index = station })
local otherNamed = setmetatable({ sprite = "other_0" }, { __index = unrelated })
ISWorldObjectContextMenu.fetchVars.fluidcontainer = { damagedBarrel, otherNamed, damagedBucket, unrelated }
callbacks.OnPreFillWorldObjectContextMenu(0, menu(), { damagedBarrel, damagedBucket, unrelated })
assert(damagedBarrel:getSpriteName() == "Alembic_Barrel_0")
assert(damagedBarrel.name == "IGUI_AlembicDistilling_BarrelName")
assert(damagedBucket:getSpriteName() == "Alembic_Bucket_0")
assert(damagedBucket.name == "IGUI_AlembicDistilling_StationaryName")
assert(not unrelated:getSpriteName() and not AlembicDistilling.isStationaryDistillery(unrelated))
local fluidObjects = ISWorldObjectContextMenu.fetchVars.fluidcontainer
assert(#fluidObjects == 2 and fluidObjects[1] == otherNamed and fluidObjects[2] == unrelated)
assert(AlembicDistilling.isBarrelDistillery(damagedBarrel))

local cooling = { alembicCoolingWater = 50 }
barrel.getModData = function() return cooling end
source.name, source.amount, source.capacity = "Wine", 100, 100
destination.amount, destination.capacity = 0, 2
player.level = 5
--- Возвращает пункт перегонки бочкового аппарата.
local function barrelOption()
    local context = menu()
    callbacks.OnFillWorldObjectContextMenu(0, context, { barrel })
    return context.options[1].submenu:getOptionFromName("IGUI_AlembicDistilling_Start")
end
source.strength = 1
local tooLarge = barrelOption()
assert(tooLarge.notAvailable and tooLarge.toolTip.description:find("IGUI_AlembicDistilling_OutputTooLarge", 1, true))
source.strength = nil
local blocked = barrelOption()
assert(not blocked.notAvailable and not blocked.submenu)
targetStation = barrel
blocked.callback(blocked.target, table.unpack(blocked.args))
assert(queued.output == "Vodka" and queued:isValid())
queued:perform()
callbacks.OnClientCommand(command.module, command.action, player, command.args)
assert(source.name == "Vodka" and math.abs(source.amount - 22.5) < 0.000001)
assert(cooling.alembicCoolingWater == 0 and barrel.entitySynced and destination.amount == 0)
source.name, source.amount = "Wine", 100
cooling.alembicCoolingWater = 50
multiplayer = false
local singlePlayerOption = barrelOption()
singlePlayerOption.callback(singlePlayerOption.target, table.unpack(singlePlayerOption.args))
assert(queued:isValid())
queued:perform()
assert(source.name == "Vodka" and math.abs(source.amount - 22.5) < 0.000001)
assert(cooling.alembicCoolingWater == 0)
multiplayer = true
source.name, source.amount = "Wine", 100
barrel.isLit = function() return false end
barrel.getFuelAmount = function() return 29 end
cooling.alembicCoolingWater = 0
blocked = barrelOption()
assert(blocked.notAvailable)
assert(blocked.toolTip.description:find("IGUI_AlembicDistilling_FireRequired", 1, true))
assert(blocked.toolTip.description:find("IGUI_AlembicDistilling_FuelRequired", 1, true))
assert(blocked.toolTip.description:find("IGUI_AlembicDistilling_CoolingRequired:50.000", 1, true))
source.amount = 0
blocked = barrelOption()
assert(blocked.toolTip.description:find("IGUI_AlembicDistilling_SourceRequired", 1, true))
assert(not blocked.toolTip.description:find("IGUI_AlembicDistilling_ReceiverRequired", 1, true))
print("medical menu and server validation tests passed")
