require "ISUI/ISUIHandler"
require "TimedActions/ISBaseTimedAction"

local coolingAction = ISBaseTimedAction:derive("ISAlembicCoolingAction")
local radialActive = false

--- Проверяет доступность воды и свободного места в охладителе.
function coolingAction:isValid()
    if isClient() then
        self.item = self.character:getInventory():getItemWithIDRecursiv(self.itemId)
    end
    return self.station:getObjectIndex() ~= -1
        and AlembicDistilling.isBarrelDistillery(self.station)
        and self.item ~= nil
        and self.character:getInventory():contains(self.item)
        and AlembicDistilling.isCoolingWaterSource(self.item)
        and AlembicDistilling.getCoolingWater(self.station) < AlembicDistilling.getCoolingCapacity()
end

--- Поворачивает персонажа к бочковому кубу перед заливкой.
function coolingAction:waitToStart()
    self.character:faceThisObject(self.station)
    return self.character:shouldBeTurning()
end

--- Отображает процесс заливки воды в охладитель.
function coolingAction:start()
    self.item:setJobType(getText("IGUI_AlembicDistilling_AddCoolingWater"))
    self.item:setJobDelta(0)
    self:setActionAnim("refuelgascan")
    self:setOverrideHandModels(self.item:getStaticModel(), nil)
end

--- Обновляет прогресс заливки.
function coolingAction:update()
    self.character:faceThisObject(self.station)
    self.item:setJobDelta(self:getJobDelta())
end

--- Сбрасывает индикатор при прерывании заливки.
function coolingAction:stop()
    if self.item then
        self.item:setJobDelta(0)
    end
    ISBaseTimedAction.stop(self)
end

--- Передаёт заливку серверу или выполняет её в одиночной игре.
function coolingAction:perform()
    self.item:setJobDelta(0)
    if isClient() then
        sendClientCommandV(self.character, "AlembicDistilling", "addCoolingWater",
            "x", self.station:getX(), "y", self.station:getY(), "z", self.station:getZ(),
            "index", self.station:getObjectIndex(), "receiverId", self.itemId)
    else
        if not AlembicDistilling.addCoolingWater(self.station, self.item) then
            self.character:Say(getText("IGUI_AlembicDistilling_OperationFailed"))
        end
    end
    ISBaseTimedAction.perform(self)
end

--- Создаёт действие заливки из выбранного контейнера.
function coolingAction:new(character, station, item)
    local action = ISBaseTimedAction.new(self, character)
    action.station = station
    action.item = item
    action.itemId = item:getID()
    action.maxTime = character:isTimedActionInstant() and 1 or 70 + item:getFluidContainer():getAmount() * 50
    return action
end

--- Находит ближайший бочковой куб в пределах соседних клеток.
local function findNearbyBarrel(player)
    local square = player:getCurrentSquare()
    if not square then
        return nil
    end
    local nearest, nearestDistance
    for y = -1, 1 do
        for x = -1, 1 do
            local nearby = getCell():getGridSquare(square:getX() + x, square:getY() + y, square:getZ())
            if nearby then
                local objects = nearby:getObjects()
                for index = 0, objects:size() - 1 do
                    local object = objects:get(index)
                    if AlembicDistilling.isBarrelDistillery(object) then
                        local dx = player:getX() - (object:getX() + 0.5)
                        local dy = player:getY() - (object:getY() + 0.5)
                        local distance = dx * dx + dy * dy
                        if distance <= 2.25 and (not nearestDistance or distance < nearestDistance) then
                            nearest, nearestDistance = object, distance
                        end
                    end
                end
            end
        end
    end
    return nearest
end

--- Подводит персонажа к кубу и запускает заливку из выбранного предмета.
local function startCoolingFill(player, station, item)
    if luautils.walkAdjObject(player, station, true) then
        ISInventoryPaneContextMenu.transferIfNeeded(player, item)
        ISTimedActionQueue.add(coolingAction:new(player, station, item))
    end
end

--- Показывает радиальное меню доступных контейнеров с водой.
local function showCoolingMenu(player, station)
    local menu = getPlayerRadialMenu(player:getPlayerNum())
    if menu:isReallyVisible() then
        menu:undisplay()
        return
    end
    menu:clear()
    local sources = player:getInventory():getAllEvalRecurse(AlembicDistilling.isCoolingWaterSource, ArrayList.new())
    if AlembicDistilling.getCoolingWater(station) >= AlembicDistilling.getCoolingCapacity() then
        menu:addSlice(getText("IGUI_AlembicDistilling_CoolingFull"), getTexture("Item_WaterDrop"))
    elseif sources:size() == 0 then
        menu:addSlice(getText("IGUI_AlembicDistilling_NoCoolingSource"), getTexture("Item_WaterDrop"))
    else
        for index = 0, sources:size() - 1 do
            local item = sources:get(index)
            local label = getText("IGUI_AlembicDistilling_AddCoolingFrom", item:getDisplayName(),
                string.format("%.2f", item:getFluidContainer():getAmount()))
            menu:addSlice(label, getTexture("Item_WaterDrop"), startCoolingFill, player, station, item)
        end
    end
    menu:center()
    menu:addToUIManager()
end

local originalKeyStart = ISUIHandler.onKeyStartPressed
local originalKeyRelease = ISUIHandler.onKeyPressed

--- Использует клавишу радиального меню машины рядом с бочковым кубом.
ISUIHandler.onKeyStartPressed = function(key)
    local player = getSpecificPlayer(0)
    if getCore():isKey(KeybindId.VEHICLE_RADIAL_MENU, key) and player and not player:isDead()
            and not ISVehicleMenu.getVehicleToInteractWith(player)
            and not AnimalContextMenu.getAnimalToInteractWith(player) then
        local station = findNearbyBarrel(player)
        if station then
            radialActive = true
            showCoolingMenu(player, station)
            return
        end
    end
    originalKeyStart(key)
end

--- Не переключает интерфейс при отпускании клавиши меню охладителя.
ISUIHandler.onKeyPressed = function(key)
    if radialActive and getCore():isKey(KeybindId.VEHICLE_RADIAL_MENU, key) then
        radialActive = false
        local menu = getPlayerRadialMenu(0)
        if not getCore():getOptionRadialMenuKeyToggle() and menu:isReallyVisible() then
            menu:undisplay()
        end
        return
    end
    originalKeyRelease(key)
end
