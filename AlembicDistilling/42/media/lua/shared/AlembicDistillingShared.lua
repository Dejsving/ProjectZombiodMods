local allowedAlcohol = {
    Beer = true,
    Brandy = true,
    Champagne = true,
    Cider = true,
    CoffeeLiqueur = true,
    Curacao = true,
    Gin = true,
    Mead = true,
    Port = true,
    Rum = true,
    Scotch = true,
    Sherry = true,
    Tequila = true,
    Vermouth = true,
    Vodka = true,
    Whiskey = true,
    Wine = true,
}

local baseEfficiency = 0.70
local targetAlcohol = 0.40
local minimumHeat = 1.6
local minimumBatchAmount = 0.1
local minimumStationFuel = 30
local coolingCapacity = 50
local coolingPerLitre = 0.5
local cookingXpPerLitre = 2
local alembicType = "AlembicDistilling.Alembic_Portable"
local stationarySprites = {
    alembic_tier3_0 = true,
    alembic_tier3_1 = true,
    alembic_tier3_2 = true,
    alembic_tier3_3 = true,
}
local barrelSprites = {
    alembic_tier4_0 = true,
    alembic_tier4_1 = true,
    alembic_tier4_2 = true,
    alembic_tier4_3 = true,
}

AlembicDistilling = AlembicDistilling or {}

--- Возвращает пригодность перегоняемой жидкости по типу и чистоте.
local function getAllowedFluid(container)
    if not container or container:isEmpty() or not container:isPureFluid(container:getPrimaryFluid()) then
        return nil
    end

    local fluid = container:getPrimaryFluid()
    if not fluid or not allowedAlcohol[fluid:getFluidTypeString()] then
        return nil
    end

    return fluid
end

--- Возвращает true, если объём жидкости достаточен для перегонки.
local function hasMinimumBatchAmount(container)
    return container and container:getAmount() >= minimumBatchAmount
end

--- Рассчитывает коэффициент перегонки по уровню навыка Cooking персонажа.
local function getDistillationEfficiency(character)
    if not character then
        return baseEfficiency
    end

    local cookingLevel = math.max(0, math.min(10, character:getPerkLevel(Perks.Cooking)))
    return baseEfficiency + cookingLevel / 100
end

--- Рассчитывает награду Cooking за объём сырья с округлением до двух знаков.
local function getCookingXp(sourceAmount)
    return math.floor(sourceAmount * cookingXpPerLitre * 100 + 0.5) / 100
end

--- Рассчитывает выход водки 40% из содержимого перегонного аппарата.
function AlembicDistilling.getVodkaAmount(container, character)
    local fluid = getAllowedFluid(container)
    if not fluid or not hasMinimumBatchAmount(container) then
        return 0
    end

    local alcoholStrength = fluid:getProperties():getAlcohol()
    return container:getAmount() * alcoholStrength * getDistillationEfficiency(character) / targetAlcohol
end

--- Возвращает true, если контейнер установленного предмета принадлежит стационарному кубу.
function AlembicDistilling.isStationaryDistillery(object)
    if not object or not instanceof(object, "IsoFireplace") then
        return false
    end

    local fluidContainer = object:getFluidContainer()
    local sprite = object:getSprite()
    if not fluidContainer then
        return false
    end
    local name = sprite and sprite:getName()
    return math.abs(fluidContainer:getCapacity() - 10) < 0.001
            and (object:getModData().alembicDistillingStation == true or stationarySprites[name] == true)
        or math.abs(fluidContainer:getCapacity() - 100) < 0.001 and barrelSprites[name] == true
end

--- Определяет бочковой куб по зарегистрированному спрайту и вместимости.
function AlembicDistilling.isBarrelDistillery(object)
    if not AlembicDistilling.isStationaryDistillery(object) then
        return false
    end
    local sprite = object:getSprite()
    return sprite ~= nil and barrelSprites[sprite:getName()] == true
end

--- Возвращает количество воды во внутреннем охладителе бочкового куба.
function AlembicDistilling.getCoolingWater(object)
    return math.max(0, math.min(coolingCapacity, tonumber(object:getModData().alembicCoolingWater) or 0))
end

--- Рассчитывает необходимый для текущей партии объём охлаждающей воды.
function AlembicDistilling.getRequiredCoolingWater(object)
    if not AlembicDistilling.isBarrelDistillery(object) then
        return 0
    end
    return object:getFluidContainer():getAmount() * coolingPerLitre
end

--- Проверяет, что предмет содержит только воду, пригодную для охлаждения.
function AlembicDistilling.isCoolingWaterSource(item)
    local container = item and item:getFluidContainer()
    if not container or container:isEmpty() then
        return false
    end
    local fluid = container:getPrimaryFluid()
    return fluid ~= nil and container:isPureFluid(fluid)
        and (fluid:getFluidTypeString() == "Water" or fluid:getFluidTypeString() == "TaintedWater")
end

--- Переливает воду из предмета во внутренний резервуар и синхронизирует изменения.
function AlembicDistilling.addCoolingWater(object, item)
    if not AlembicDistilling.isBarrelDistillery(object) or not AlembicDistilling.isCoolingWaterSource(item) then
        return false
    end
    local current = AlembicDistilling.getCoolingWater(object)
    local container = item:getFluidContainer()
    local amount = math.min(container:getAmount(), coolingCapacity - current)
    if amount <= 0 then
        return false
    end
    container:adjustAmount(container:getAmount() - amount)
    object:getModData().alembicCoolingWater = current + amount
    item:syncItemFields()
    object:transmitModData()
    return true
end

--- Возвращает вместимость внутреннего резервуара охлаждения.
function AlembicDistilling.getCoolingCapacity()
    return coolingCapacity
end

--- Возвращает true, если предмет подходит для приёма рассчитанного объёма водки.
function AlembicDistilling.isValidReceiver(item, vodkaAmount)
    local container = item and item:getFluidContainer()
    if not container or container:getFreeCapacity() + 0.0001 < vodkaAmount then
        return false
    end

    if container:isEmpty() then
        return true
    end

    local primaryFluid = container:getPrimaryFluid()
    return container:isPureFluid(primaryFluid)
        and primaryFluid:getFluidTypeString() == "Vodka"
end

--- Проверяет готовность стационарного куба, топлива и сырья к перегонке.
function AlembicDistilling.canStartStationaryDistillation(object, character)
    if not AlembicDistilling.isStationaryDistillery(object)
            or not object:isLit()
            or object:getFuelAmount() < minimumStationFuel then
        return false
    end

    local container = object:getFluidContainer()
    return hasMinimumBatchAmount(container)
        and getAllowedFluid(container) ~= nil
        and AlembicDistilling.getVodkaAmount(container, character) > 0
        and (not AlembicDistilling.isBarrelDistillery(object)
            or AlembicDistilling.getCoolingWater(object) >= AlembicDistilling.getRequiredCoolingWater(object))
end

--- Выполняет перегонку из стационарного куба в выбранный контейнер.
function AlembicDistilling.processStationaryDistillation(character, object, receiver)
    if not character or not AlembicDistilling.canStartStationaryDistillation(object, character) then
        return false
    end

    local sourceContainer = object:getFluidContainer()
    local sourceAmount = sourceContainer:getAmount()
    local vodkaAmount = AlembicDistilling.getVodkaAmount(sourceContainer, character)
    if not AlembicDistilling.isValidReceiver(receiver, vodkaAmount) then
        return false
    end

    if AlembicDistilling.isBarrelDistillery(object) then
        object:getModData().alembicCoolingWater = math.max(0,
            AlembicDistilling.getCoolingWater(object) - AlembicDistilling.getRequiredCoolingWater(object))
        object:transmitModData()
    end
    sourceContainer:Empty()
    receiver:getFluidContainer():addFluid(Fluid.Get("Vodka"), vodkaAmount)
    object:sync()
    receiver:syncItemFields()
    addXp(character, Perks.Cooking, getCookingXp(sourceAmount))
    return true
end

--- Проверяет, можно ли перегнать содержимое выбранного нагретого аламбика.
function RecipeCodeOnTest.alembicDistill(item, character)
    if not item or item:getFullType() ~= alembicType then
        return true
    end

    local container = item:getFluidContainer()
    return item:getItemHeat() > minimumHeat
        and hasMinimumBatchAmount(container)
        and getAllowedFluid(container) ~= nil
end

--- Заменяет содержимое аламбика водкой 40% и начисляет XP Cooking за объём сырья.
function RecipeCodeOnCreate.alembicDistill(recipeData, character)
    local items = recipeData:getAllKeepInputItems()
    if not items or items:size() == 0 then
        return
    end

    local alembic = items:get(0)
    if not alembic or alembic:getFullType() ~= alembicType then
        return
    end

    local container = alembic:getFluidContainer()
    local sourceFluid = getAllowedFluid(container)
    if not sourceFluid or not hasMinimumBatchAmount(container) then
        return
    end

    local sourceAmount = container:getAmount()
    local vodkaAmount = AlembicDistilling.getVodkaAmount(container, character)

    container:Empty()
    container:addFluid(Fluid.Get("Vodka"), vodkaAmount)
    alembic:sendSyncEntity(nil)
    addXp(character, Perks.Cooking, getCookingXp(sourceAmount))
end