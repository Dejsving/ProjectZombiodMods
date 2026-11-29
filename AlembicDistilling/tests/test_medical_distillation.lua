RecipeCodeOnTest = {}
RecipeCodeOnCreate = {}
Perks = { Cooking = "Cooking" }
Fluid = { Get = function(name) return { name = name } end }
function instanceof(object, kind) return object.kind == kind end
function addXp(character, perk, amount) character.xp = (character.xp or 0) + amount end
function getText(key) return key end

dofile("AlembicDistilling\\42\\media\\lua\\shared\\AlembicDistillingShared.lua")

--- Создаёт жидкостный контейнер для проверки.
local function tank(capacity, amount, name, pure)
    local container = { capacity = capacity, amount = amount, name = name, pure = pure ~= false }
    function container:getCapacity() return self.capacity end
    function container:getAmount() return self.amount end
    function container:getFreeCapacity() return self.capacity - self.amount end
    function container:isEmpty() return self.amount == 0 end
    function container:getPrimaryFluid()
        return {
            getFluidTypeString = function() return self.name end,
            getProperties = function() return { getAlcohol = function() return self.strength or 0.4 end } end,
        }
    end
    function container:isPureFluid() return self.pure end
    function container:Empty() self.amount = 0 end
    function container:addFluid(fluid, value) self.name = fluid.name; self.amount = self.amount + value end
    return container
end

--- Создаёт персонажа с заданным навыком.
local function player(level)
    return {
        level = level,
        getPerkLevel = function(self) return self.level end,
        Say = function(self, message) self.message = message end,
    }
end

--- Создаёт имитацию стационарного аппарата.
local function station(capacity, sprite, source)
    return {
        kind = "IsoFireplace",
        data = { alembicCoolingWater = 50 },
        getSprite = function() return { getName = function() return sprite end } end,
        getFluidContainer = function() return source end,
        getModData = function(self) return self.data end,
        isLit = function() return true end,
        getFuelAmount = function() return 30 end,
        transmitModData = function() end,
        sync = function() end,
        sendSyncEntity = function(self) self.entitySynced = true end,
    }
end

--- Проверяет равенство дробных объёмов с допустимой погрешностью.
local function close(actual, expected)
    assert(math.abs(actual - expected) < 0.000001, tostring(actual) .. " ~= " .. tostring(expected))
end

local p = player(5)
local vodka = tank(100, 1, "Vodka")
assert(AlembicDistilling.getDistillationOutput(vodka) == "RubbingAlcohol")
assert(AlembicDistilling.getDistillationOutput(tank(1, 1, "Wine")) == "Vodka")
assert(AlembicDistilling.getDistillationOutput(tank(1, 1, "Vodka", false)) == "Vodka")
close(AlembicDistilling.getMedicalAlcoholAmount(vodka, p), 0.28)
close(AlembicDistilling.getMedicalAlcoholAmount(vodka, player(10)), 0.32)
assert(AlembicDistilling.getMedicalAlcoholAmount(vodka, player(4)) == 0)
assert(AlembicDistilling.getMedicalAlcoholAmount(tank(1, 1, "Wine"), p) == 0)
assert(AlembicDistilling.getMedicalAlcoholAmount(tank(1, 1, "Vodka", false), p) == 0)
assert(AlembicDistilling.getMedicalAlcoholAmount(tank(1, 0.099, "Vodka"), p) == 0)
assert(AlembicDistilling.getOutputAmount(vodka, p, "unknown") == 0)

for _, spec in ipairs({
    { 10, "Alembic_Bucket_0" },
    { 100, "Alembic_Barrel_1" },
}) do
    local source = tank(spec[1], 1, "Vodka")
    local still = station(spec[1], spec[2], source)
    assert(AlembicDistilling.isStationaryDistillery(still))
    assert(not AlembicDistilling.processStationaryDistillation(player(4), still, "RubbingAlcohol"))
    assert(not AlembicDistilling.processStationaryDistillation(p, still, "Vodka"))
    assert(source.amount == 1)
    assert(AlembicDistilling.processStationaryDistillation(p, still, "RubbingAlcohol"))
    assert(still.entitySynced and source.name == "RubbingAlcohol")
    close(source.amount, 0.28)
    if spec[1] == 100 then close(still.data.alembicCoolingWater, 49.5) end
end
close(p.xp, 4)

local largeBatch = tank(100, 100, "Wine")
largeBatch.strength = 0.12
local barrel = station(100, "Alembic_Barrel_0", largeBatch)
local winePlayer = player(5)
barrel.data.alembicCoolingWater = 49
assert(not AlembicDistilling.processStationaryDistillation(winePlayer, barrel, "Vodka"))
assert(largeBatch.name == "Wine" and largeBatch.amount == 100)
barrel.data.alembicCoolingWater = 50
largeBatch.strength = 1
assert(not AlembicDistilling.processStationaryDistillation(winePlayer, barrel, "Vodka"))
assert(largeBatch.name == "Wine" and largeBatch.amount == 100 and barrel.data.alembicCoolingWater == 50)
largeBatch.strength = 0.12
assert(AlembicDistilling.processStationaryDistillation(winePlayer, barrel, "Vodka"))
assert(largeBatch.name == "Vodka" and barrel.entitySynced and barrel.data.alembicCoolingWater == 0)
close(largeBatch.amount, 22.5)
close(winePlayer.xp, 200)

local portableTank = tank(1.5, 1, "Vodka")
local portable = {
    getFullType = function() return "AlembicDistilling.Alembic_Portable" end,
    getFluidContainer = function() return portableTank end,
    getItemHeat = function(self) return self.heat end,
    sendSyncEntity = function(self) self.synced = true end,
    heat = 2,
}
local input = { size = function() return 1 end, get = function() return portable end }
local recipeData = { getAllKeepInputItems = function() return input end }
assert(not RecipeCodeOnTest.alembicDistillMedical(portable, player(4)))
assert(RecipeCodeOnTest.alembicDistillMedical(portable, p))
portable.heat = 1
RecipeCodeOnCreate.alembicDistillMedical(recipeData, p)
assert(portableTank.amount == 1 and p.message == "IGUI_AlembicDistilling_OperationFailed")
portable.heat = 2
RecipeCodeOnCreate.alembicDistillMedical(recipeData, p)
assert(portable.synced and portableTank.name == "RubbingAlcohol")
close(portableTank.amount, 0.28)
close(p.xp, 6)
print("medical distillation tests passed")
