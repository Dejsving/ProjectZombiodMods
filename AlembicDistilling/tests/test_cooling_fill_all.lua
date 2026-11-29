RecipeCodeOnTest, RecipeCodeOnCreate = {}, {}
function instanceof(object, kind) return object.kind == kind end
function getText(key) return key end
local multiplayer = false
function isClient() return multiplayer end
package.preload["TimedActions/ISBaseTimedAction"] = function() end
ISBaseTimedAction = {
    derive = function(self) return setmetatable({}, { __index = self }) end,
    new = function(self, character) return setmetatable({ character = character }, { __index = self }) end,
    perform = function() end,
}
local onCommand
Events = { OnClientCommand = { Add = function(callback) onCommand = callback end } }
ArrayList = { new = function() return {} end }
luautils = { walkAdjObject = function() return true end }
ISInventoryPaneContextMenu = { transferIfNeeded = function() end }
local queue = {}
ISTimedActionQueue = { add = function(action) queue[#queue + 1] = action end }
ISContextMenu = { getNew = function() return {
    options = {},
    addOption = function(self, name, target, callback, ...)
        local option = { name = name, target = target, callback = callback, args = { ... } }
        self.options[#self.options + 1] = option
        return option
    end,
} end }

--- Создаёт предмет с заданным объёмом воды.
local function water(id, amount, name)
    local tank = { amount = amount }
    function tank:getAmount() return self.amount end
    function tank:isEmpty() return self.amount <= 0 end
    function tank:getPrimaryFluid() return { getFluidTypeString = function() return name end } end
    function tank:isPureFluid() return true end
    function tank:adjustAmount(value) self.amount = value end
    return {
        tank = tank,
        getID = function() return id end,
        getFluidContainer = function() return tank end,
        getDisplayName = function() return "water" end,
        setJobDelta = function() end,
        syncItemFields = function(self) self.synced = true end,
    }
end
local items = {}
local inventory = {
    getAllEvalRecurse = function(self, predicate)
        local found = {}
        for _, item in ipairs(items) do if predicate(item) then found[#found + 1] = item end end
        return { size = function() return #found end, get = function(_, index) return found[index + 1] end }
    end,
    getItemWithIDRecursiv = function(self, id)
        for _, item in ipairs(items) do if item:getID() == id then return item end end
    end,
    contains = function(self, item) return self:getItemWithIDRecursiv(item:getID()) == item end,
}
local player = {
    getInventory = function() return inventory end,
    isTimedActionInstant = function() return false end,
    getX = function() return 0.5 end,
    getY = function() return 0.5 end,
    getZ = function() return 0 end,
    getOnlineID = function() return 1 end,
    Say = function(self, text) self.message = text end,
}
local station = {
    kind = "IsoFireplace",
    data = {},
    getFluidContainer = function() return {} end,
    getSprite = function() return { getName = function() return "Alembic_Barrel_0" end } end,
    getModData = function(self) return self.data end,
    getObjectIndex = function() return 0 end,
    getX = function() return 0 end,
    getY = function() return 0 end,
    getZ = function() return 0 end,
    transmitModData = function() end,
}
local objects = { size = function() return 1 end, get = function() return station end }
function getCell() return { getGridSquare = function() return { getObjects = function() return objects end } end } end
local rejected = 0
function sendServerCommand() rejected = rejected + 1 end
function sendClientCommandV(character, module, action, ...)
    local values, args = { ... }, {}
    for i = 1, #values, 2 do args[values[i]] = values[i + 1] end
    onCommand(module, action, character, args)
end
dofile("AlembicDistilling\\42\\media\\lua\\shared\\AlembicDistillingShared.lua")
dofile("AlembicDistilling\\42\\media\\lua\\server\\AlembicDistillingServer.lua")
local cooling = dofile("AlembicDistilling\\42\\media\\lua\\client\\AlembicCoolingMenu.lua")

--- Возвращает меню заполнения охлаждающей воды.
local function options()
    local parent = ISContextMenu.getNew()
    function parent:addSubMenu(option, submenu) option.submenu = submenu end
    cooling.addOption(parent, player, station)
    return parent.options[1].submenu.options
end

for _, online in ipairs({ false, true }) do
    multiplayer, queue, rejected = online, {}, 0
    station.data.alembicCoolingWater = 0
    items = { water(1, 20, "Water"), water(2, 20, "TaintedWater"),
        water(3, 20, "Water"), water(4, 20, "Water"), water(5, 5, "Wine") }
    local available = options()
    assert(available[1].name == "IGUI_AlembicDistilling_AddCoolingAll")
    assert(#available == 5)
    available[1].callback(available[1].target, table.unpack(available[1].args))
    assert(#queue == 3)
    for _, action in ipairs(queue) do assert(action:isValid()); action:perform() end
    assert(AlembicDistilling.getCoolingWater(station) == 50 and rejected == 0)
    assert(items[1].tank.amount == 0 and items[2].tank.amount == 0)
    assert(items[3].tank.amount == 10 and items[4].tank.amount == 20 and items[5].tank.amount == 5)
    assert(options()[1].name == "IGUI_AlembicDistilling_CoolingFull")
end
print("cooling fill all tests passed")
