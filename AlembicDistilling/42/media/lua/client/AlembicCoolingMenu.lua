require "TimedActions/ISBaseTimedAction"

local coolingAction = ISBaseTimedAction:derive("ISAlembicCoolingAction")
local coolingMenu = {}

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

--- Подводит персонажа к кубу и запускает заливку из выбранного предмета.
local function startCoolingFill(player, station, item)
    if luautils.walkAdjObject(player, station, true) then
        ISInventoryPaneContextMenu.transferIfNeeded(player, item)
        ISTimedActionQueue.add(coolingAction:new(player, station, item))
    end
end

--- Ставит в очередь заливку из доступных контейнеров до заполнения охладителя.
local function startCoolingFillAll(player, station, sources)
    if not luautils.walkAdjObject(player, station, true) then
        return
    end
    local remaining = AlembicDistilling.getCoolingCapacity() - AlembicDistilling.getCoolingWater(station)
    local queued = false
    local inventory = player:getInventory()
    for _, source in ipairs(sources) do
        if remaining <= 0 then
            break
        end
        local item = inventory:getItemWithIDRecursiv(source:getID())
        if item and AlembicDistilling.isCoolingWaterSource(item) then
            ISInventoryPaneContextMenu.transferIfNeeded(player, item)
            ISTimedActionQueue.add(coolingAction:new(player, station, item))
            remaining = remaining - item:getFluidContainer():getAmount()
            queued = true
        end
    end
    if not queued then
        player:Say(getText("IGUI_AlembicDistilling_OperationFailed"))
    end
end

--- Добавляет уровень охлаждающей воды и выбор доступного контейнера.
function coolingMenu.addOption(menu, player, station)
    local option = menu:addOption(getText("IGUI_AlembicDistilling_CoolingLevel",
        string.format("%.3f", AlembicDistilling.getCoolingWater(station)),
        AlembicDistilling.getCoolingCapacity()))
    local sourceMenu = ISContextMenu:getNew(menu)
    menu:addSubMenu(option, sourceMenu)
    local sources = player:getInventory():getAllEvalRecurse(AlembicDistilling.isCoolingWaterSource, ArrayList.new())
    if AlembicDistilling.getCoolingWater(station) >= AlembicDistilling.getCoolingCapacity() then
        sourceMenu:addOption(getText("IGUI_AlembicDistilling_CoolingFull")).notAvailable = true
    elseif sources:size() == 0 then
        sourceMenu:addOption(getText("IGUI_AlembicDistilling_NoCoolingSource")).notAvailable = true
    else
        local allSources = {}
        for index = 0, sources:size() - 1 do
            table.insert(allSources, sources:get(index))
        end
        sourceMenu:addOption(getText("IGUI_AlembicDistilling_AddCoolingAll"),
            player, startCoolingFillAll, station, allSources)
        for index = 0, sources:size() - 1 do
            local item = sources:get(index)
            local label = getText("IGUI_AlembicDistilling_AddCoolingFrom", item:getDisplayName(),
                string.format("%.2f", item:getFluidContainer():getAmount()))
            sourceMenu:addOption(label, player, startCoolingFill, station, item)
        end
    end
end

return coolingMenu
