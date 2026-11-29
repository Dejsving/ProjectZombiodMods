--- Находит стационарный куб по координатам и индексу для серверной команды.
local function findStation(args)
    local square = getCell():getGridSquare(args.x, args.y, args.z)
    if not square or args.index < 0 or args.index >= square:getObjects():size() then
        return nil
    end

    local object = square:getObjects():get(args.index)
    if AlembicDistilling.isStationaryDistillery(object) then
        return object
    end
    return nil
end

--- Уведомляет клиента, если состояние аппарата изменилось до обработки операции.
local function rejectOperation(character)
    sendServerCommand(character, "AlembicDistilling", "operationFailed", {
        playerId = character:getOnlineID(),
    })
end

--- Принимает подтверждённое клиентом завершение перегонки и повторно проверяет данные на сервере.
local function onClientCommand(module, command, character, args)
    if module ~= "AlembicDistilling"
            or (command ~= "distillStation" and command ~= "addCoolingWater")
            or not character or not args
            or type(args.x) ~= "number" or type(args.y) ~= "number"
            or type(args.z) ~= "number" or type(args.index) ~= "number"
            or (command == "addCoolingWater" and type(args.receiverId) ~= "number") then
        return
    end

    local station = findStation(args)
    if not station then
        rejectOperation(character)
        return
    end

    local distanceX = character:getX() - (station:getX() + 0.5)
    local distanceY = character:getY() - (station:getY() + 0.5)
    if character:getZ() ~= station:getZ() or distanceX * distanceX + distanceY * distanceY > 9 then
        rejectOperation(character)
        return
    end

    local success
    if command == "addCoolingWater" then
        local source = character:getInventory():getItemWithIDRecursiv(args.receiverId)
        if not source then
            rejectOperation(character)
            return
        end
        success = AlembicDistilling.addCoolingWater(station, source)
    else
        success = AlembicDistilling.processStationaryDistillation(character, station, args.output)
    end
    if not success then
        rejectOperation(character)
    end
end

Events.OnClientCommand.Add(onClientCommand)