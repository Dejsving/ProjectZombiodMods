require "TimedActions/ISBaseTimedAction"
local coolingMenu = require "AlembicCoolingMenu"

--- Восстанавливает повреждённый прежний визуал зарегистрированным мировым спрайтом.
local function repairStationSprite(object)
    if not object then
        return
    end

    object = object:getMasterObject() or object
    if not AlembicDistilling.isStationaryDistillery(object) then
        return
    end

    local sprite = object:getSprite()
    local spriteName = sprite and sprite:getName()
    if not spriteName then
        object:setSprite(getSprite("Alembic_Bucket_0"))
    end

    local nameKey = AlembicDistilling.isBarrelDistillery(object)
        and "IGUI_AlembicDistilling_BarrelName" or "IGUI_AlembicDistilling_StationaryName"
    object:setName(getText(nameKey))
end

--- Подготавливает куб до штатного Java-кода построения меню жидкости.
local function onPreFillWorldObjectContextMenu(playerNumber, context, worldObjects)
    for _, object in ipairs(worldObjects) do
        repairStationSprite(object)
        local master = object:getMasterObject() or object
        if AlembicDistilling.isStationaryDistillery(master) then
            context.dontShowLiquidOption = true
        end
    end
end

--- Восстанавливает повреждённый куб после его появления в мире.
local function onObjectAdded(object)
    repairStationSprite(object)
end

--- Проверяет рядом с персонажем старые объекты, сохранённые с пустым именем спрайта.
local function onPlayerMove(player)
    local currentSquare = player:getCurrentSquare()
    if not currentSquare then
        return
    end

    for offsetY = -1, 1 do
        for offsetX = -1, 1 do
            local square = getCell():getGridSquare(
                currentSquare:getX() + offsetX,
                currentSquare:getY() + offsetY,
                currentSquare:getZ()
            )
            if square then
                local objects = square:getObjects()
                for index = 0, objects:size() - 1 do
                    repairStationSprite(objects:get(index))
                end
            end
        end
    end
end

--- Собирает без повторов аппараты среди выбранных мировых объектов.
local function getStations(worldObjects)
    local stations, seen = {}, {}
    for _, object in ipairs(worldObjects) do
        object = object:getMasterObject() or object
        if not seen[object] and AlembicDistilling.isStationaryDistillery(object) then
            seen[object] = true
            table.insert(stations, object)
        end
    end
    return stations
end

--- Собирает подходящие приёмники дистиллята из всего инвентаря персонажа.
local function getReceivers(character, amount, output)
    return character:getInventory():getAllEvalRecurse(function(item)
        return AlembicDistilling.isValidReceiver(item, amount, output)
    end, ArrayList.new())
end

--- Создаёт контролируемое сервером действие перегонки в стационарном кубе.
local stationaryDistillAction = ISBaseTimedAction:derive("ISAlembicDistillation")

--- Проверяет сохранность куба, нагрева, сырья и приёмника во время действия.
function stationaryDistillAction:isValid()
    if self.station:getObjectIndex() == -1 or not self.station:isLit() then
        return false
    end

    if isClient() then
        self.receiver = self.character:getInventory():getItemWithIDRecursiv(self.receiverId)
    end

    local amount = AlembicDistilling.getOutputAmount(self.station:getFluidContainer(), self.character, self.output)
    return AlembicDistilling.canStartStationaryDistillation(self.station, self.character, self.output)
        and amount > 0
        and self.receiver ~= nil
        and AlembicDistilling.isValidReceiver(self.receiver, amount, self.output)
end

--- Разворачивает персонажа к аппарату перед началом перегонки.
function stationaryDistillAction:waitToStart()
    self.character:faceThisObject(self.station)
    return self.character:shouldBeTurning()
end

--- Поддерживает анимацию и индикатор прогресса на выбранном приёмнике.
function stationaryDistillAction:update()
    self.character:faceThisObject(self.station)
    self.receiver:setJobDelta(self:getJobDelta())
end

--- Запускает визуальное действие персонажа у топки стационарного куба.
function stationaryDistillAction:start()
    self.receiver:setJobType(getText("IGUI_AlembicDistilling_Distilling"))
    self.receiver:setJobDelta(0)
    self:setActionAnim("Loot")
    self.character:SetVariable("LootPosition", "Low")
end

--- Сбрасывает индикатор прогресса при отмене действия.
function stationaryDistillAction:stop()
    if self.receiver then
        self.receiver:setJobDelta(0)
    end
    ISBaseTimedAction.stop(self)
end

--- Передаёт завершение перегонки серверу либо выполняет его в одиночной игре.
function stationaryDistillAction:perform()
    self.receiver:setJobDelta(0)
    if isClient() then
        sendClientCommandV(
            self.character,
            "AlembicDistilling",
            "distillStation",
            "x", self.station:getX(),
            "y", self.station:getY(),
            "z", self.station:getZ(),
            "index", self.station:getObjectIndex(),
            "receiverId", self.receiverId,
            "output", self.output
        )
    else
        if not AlembicDistilling.processStationaryDistillation(self.character, self.station, self.receiver, self.output) then
            self.character:Say(getText("IGUI_AlembicDistilling_OperationFailed"))
        end
    end
    ISBaseTimedAction.perform(self)
end

--- Создаёт действие перегонки для стационарного аппарата и выбранного приёмника.
function stationaryDistillAction:new(character, station, receiver, output)
    local action = ISBaseTimedAction.new(self, character)
    action.station = station
    action.receiver = receiver
    action.receiverId = receiver:getID()
    action.output = output
    action.maxTime = character:isTimedActionInstant() and 1 or 600
    return action
end

--- Запускает действие перегонки, предварительно подойдя вплотную к стационарному кубу.
local function startDistillation(worldObjects, playerNumber, station, receiver, output)
    local character = getSpecificPlayer(playerNumber)
    if not luautils.walkAdjObject(character, station, true) then
        return
    end

    ISTimedActionQueue.add(stationaryDistillAction:new(character, station, receiver, output))
end

--- Добавляет выбор приёмника для выбранного продукта перегонки.
local function addDistillationOption(menu, worldObjects, playerNumber, station, character, output, barrel)
    local amount = AlembicDistilling.getOutputAmount(station:getFluidContainer(), character, output)
    local receivers = getReceivers(character, amount, output)
    local option = menu:addOption(getText("IGUI_AlembicDistilling_Start"))
    local tooltip = ISWorldObjectContextMenu.addToolTip()
    local resultKey = output == "Vodka" and "IGUI_AlembicDistilling_ResultVodka"
        or "IGUI_AlembicDistilling_ResultMedical"
    tooltip.description = getText(resultKey)
    option.toolTip = tooltip
    if not AlembicDistilling.canStartStationaryDistillation(station, character, output)
            or receivers:size() == 0 then
        option.notAvailable = true
        local requirementsKey = barrel and "IGUI_AlembicDistilling_BarrelRequirements"
            or "IGUI_AlembicDistilling_StationaryRequirements"
        tooltip.description = tooltip.description .. " <LINE> " .. getText(requirementsKey)
        if output == "RubbingAlcohol" then
            tooltip.description = tooltip.description .. " <LINE> "
                .. getText("IGUI_AlembicDistilling_MedicalRequirements")
        end
        local required = AlembicDistilling.getRequiredCoolingWater(station)
        if barrel and required > AlembicDistilling.getCoolingWater(station) then
            tooltip.description = tooltip.description .. " <LINE> "
                .. getText("IGUI_AlembicDistilling_CoolingRequired", string.format("%.3f", required))
        end
        return
    end
    local receiverMenu = ISContextMenu:getNew(menu)
    menu:addSubMenu(option, receiverMenu)
    for index = 0, receivers:size() - 1 do
        local receiver = receivers:get(index)
        local freeAmount = FluidUtil.getAmountFormatted(receiver:getFluidContainer():getFreeCapacity())
        local label = receiver:getDisplayName() .. " (" .. freeAmount .. ")"
        receiverMenu:addOption(label, worldObjects, startDistillation, playerNumber, station, receiver, output)
    end
end

--- Добавляет интерфейс жидкости и запуска перегонки в контекстное меню стационарного куба.
--- Удаляет ванильные отдельные меню печи и жидкости для этого стационарного аппарата.
local function removeDefaultStationMenus(context, station)
    local function removeByName(name)
        if name then
            while context:getOptionFromName(name) do
                context:removeOptionByName(name)
            end
        end
    end
    removeByName(station:getTileName())
    removeByName(station:getName())
    removeByName(station:getFluidUiName())
    removeByName(ISWorldObjectContextMenu.getMoveableDisplayName(station))
end

--- Добавляет в подменю топлива штатные действия загрузки, розжига и тушения.
local function addFuelMenu(menu, worldObjects, playerNumber, station)
    local character = getSpecificPlayer(playerNumber)
    local fuelOption = menu:addOption(getText("IGUI_AlembicDistilling_Fuel"))
    local fuelMenu = ISContextMenu:getNew(menu)
    menu:addSubMenu(fuelOption, fuelMenu)

    local fireState
    if station:isLit() then
        fireState = getText("IGUI_Fireplace_Burning")
    elseif station:isSmouldering() then
        fireState = getText("IGUI_Fireplace_Smouldering")
    else
        fireState = getText("IGUI_Fireplace_Unlit")
    end

    local fuelAmount = getText(
        "IGUI_AlembicDistilling_FuelAmount",
        ISCampingMenu.timeString(station:getFuelAmount()),
        fireState
    )
    fuelMenu:addOption(fuelAmount, worldObjects, ISBBQMenu.onDisplayInfo, playerNumber, station)

    local fuelInfo = ISCampingMenu.getNearbyFuelInfo(character)
    ISCampingMenu.doAddFuelOption(
        fuelMenu,
        worldObjects,
        station:getFuelAmount(),
        fuelInfo,
        station,
        ISBBQAddFuel
    )

    if station:isLit() then
        fuelMenu:addOption(
            campingText.putOutCampfire,
            worldObjects,
            ISBBQMenu.onExtinguish,
            playerNumber,
            station
        )
    else
        ISCampingMenu.doLightFireOption(
            character,
            fuelMenu,
            worldObjects,
            station:hasFuel(),
            fuelInfo,
            station,
            ISBBQLightFromPetrol,
            ISBBQLightFromLiterature,
            ISBBQLightFromKindle
        )
    end
end

--- Добавляет жидкости из инвентаря в открытый резервуар стационарного аппарата.
local function addFluidFromItemOption(menu, worldObjects, character, station)
    local option = menu:addOption(getText("ContextMenu_AddFluidFromItem"))
    local sourceMenu = ISContextMenu:getNew(menu)
    menu:addSubMenu(option, sourceMenu)
    local sources = character:getInventory():getAllEvalRecurse(function(item)
        local container = item:getFluidContainer()
        return container
            and item:canStoreWater()
            and station:canTransferFluidFrom(container)
            and container:canPlayerEmpty()
            and not container:isEmpty()
    end, ArrayList.new())

    if sources:size() == 0 then
        option.notAvailable = true
        return
    end

    for index = 0, sources:size() - 1 do
        local source = sources:get(index)
        sourceMenu:addOption(
            source:getName(),
            worldObjects,
            ISWorldObjectContextMenu.onAddFluidFromItem,
            station,
            source,
            character
        )
    end
end

--- Добавляет debug-выбор жидкости для тестирования резервуара аппарата.
local function addDebugFluidOption(menu, station)
    if not getDebug() then
        return
    end

    local option = menu:addDebugOption(getText("ContextMenu_AddFluid"))
    local fluidMenu = ISContextMenu:getNew(menu)
    menu:addSubMenu(option, fluidMenu)
    local fluidNames = FluidType.getAllFluidName()
    local container = station:getFluidContainer()
    for index = 0, fluidNames:size() - 1 do
        fluidMenu:addOption(
            fluidNames:get(index),
            container,
            ISFluidContainerMenu.addDebugFluid,
            fluidNames:get(index),
            nil
        )
    end
end

--- Собирает меню топлива, жидкости и перегонки для одного аппарата.
local function addStationMenu(playerNumber, context, worldObjects, station)
    local character = getSpecificPlayer(playerNumber)
    local fluidContainer = station:getFluidContainer()
    local barrel = AlembicDistilling.isBarrelDistillery(station)
    local nameKey = barrel and "IGUI_AlembicDistilling_BarrelName" or "IGUI_AlembicDistilling_StationaryName"
    local rootOption = context:addOption(getText(nameKey))
    local menu = ISContextMenu:getNew(context)
    context:addSubMenu(rootOption, menu)

    addFuelMenu(menu, worldObjects, playerNumber, station)
    if barrel then
        coolingMenu.addOption(menu, character, station)
    end

    local liquidOption = menu:addOption(getText("ContextMenu_AlembicDistilling_Liquid"))
    local liquidMenu = ISContextMenu:getNew(menu)
    menu:addSubMenu(liquidOption, liquidMenu)
    liquidMenu:addOption(getText("Fluid_Show_Info"), playerNumber, ISWorldObjectContextMenu.onFluidInfo, fluidContainer)
    liquidMenu:addOption(getText("Fluid_Transfer_Fluids"), playerNumber, ISWorldObjectContextMenu.onFluidTransfer, fluidContainer)
    addDebugFluidOption(liquidMenu, station)
    addFluidFromItemOption(liquidMenu, worldObjects, character, station)

    local output = AlembicDistilling.getDistillationOutput(fluidContainer)
    addDistillationOption(menu, worldObjects, playerNumber, station, character, output, barrel)
end

--- Заменяет стандартные пункты отдельных аппаратов их собственными меню.
local function fillStationContextMenu(playerNumber, context, worldObjects)
    local stations = getStations(worldObjects)
    for _, station in ipairs(stations) do
        removeDefaultStationMenus(context, station)
    end
    for _, station in ipairs(stations) do
        addStationMenu(playerNumber, context, worldObjects, station)
    end
end

--- Сообщает персонажу об отклонённой сервером операции.
local function onServerCommand(module, command, args)
    if module ~= "AlembicDistilling" or command ~= "operationFailed" or not args then
        return
    end
    local character = getPlayerByOnlineID(args.playerId)
    if character then
        character:Say(getText("IGUI_AlembicDistilling_OperationFailed"))
    end
end

Events.OnObjectAdded.Add(onObjectAdded)
Events.OnPlayerMove.Add(onPlayerMove)
Events.OnPreFillWorldObjectContextMenu.Add(onPreFillWorldObjectContextMenu)
Events.OnFillWorldObjectContextMenu.Add(fillStationContextMenu)
Events.OnServerCommand.Add(onServerCommand)