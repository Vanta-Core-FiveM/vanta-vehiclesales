-- vanta-vehiclesales client: blips, the sell point prompt, the contracts on the cars on display and the pages.
-- The server spawns the cars on display and decides everything; this side only asks.

Core = exports['vanta-core']:GetCoreObject()
RegisterNetEvent('Vanta:Client:UpdateObject', function() Core = exports['vanta-core']:GetCoreObject() end)

local listings = {}   -- from the server: { id, zone, spot, mine, netId }
local targeted = {}   -- [netId] = entity with a target option
local dressed = {}    -- [entity] = true once its paint and mods are on
local pageOpen = false

local function ui(action, data) SendNUIMessage({ action = action, data = data }) end
local function notify(key, kind) Core.Functions.Notify(Lang:t(key), kind) end

local function refresh()
    listings = Core.Functions.TriggerCallback('vanta-vehiclesales:server:Listings') or {}
end

RegisterNetEvent('vanta-vehiclesales:client:Refresh', function()
    if LocalPlayer.state.isLoggedIn then refresh() end
end)
RegisterNetEvent('Vanta:Client:OnPlayerLoaded', refresh)
CreateThread(function() if LocalPlayer.state.isLoggedIn then refresh() end end)

local function control(vehicle)
    if NetworkHasControlOfEntity(vehicle) then return true end
    local timeout = GetGameTimer() + 1500
    NetworkRequestControlOfEntity(vehicle)
    while not NetworkHasControlOfEntity(vehicle) and GetGameTimer() < timeout do
        Wait(10)
        NetworkRequestControlOfEntity(vehicle)
    end
    return NetworkHasControlOfEntity(vehicle)
end

-- ── Pages ──────────────────────────────────────────────────────────────────

local function openPage(kind, data)
    pageOpen = true
    SetNuiFocus(true, true)
    ui(kind, data)
end

local function closePage()
    pageOpen = false
    SetNuiFocus(false, false)
    ui('close')
end

local function openSell()
    if pageOpen then return end
    local info = Core.Functions.TriggerCallback('vanta-vehiclesales:server:SellInfo')
    if info then openPage('sell', info) end
end

local function openContract(id)
    if pageOpen then return end
    local contract = Core.Functions.TriggerCallback('vanta-vehiclesales:server:Contract', id)
    if contract then openPage('contract', contract) end
end

RegisterNUICallback('action', function(data, cb)
    if not pageOpen or type(data) ~= 'table' then return cb({}) end
    local ok
    if data.action == 'list' then
        ok = Core.Functions.TriggerCallback('vanta-vehiclesales:server:List', tonumber(data.price), tostring(data.description or ''))
    elseif data.action == 'sellBack' then
        ok = Core.Functions.TriggerCallback('vanta-vehiclesales:server:SellBack')
    elseif data.action == 'buy' then
        ok = Core.Functions.TriggerCallback('vanta-vehiclesales:server:Buy', tonumber(data.id))
    elseif data.action == 'takeBack' then
        ok = Core.Functions.TriggerCallback('vanta-vehiclesales:server:TakeBack', tonumber(data.id))
    end
    if ok then closePage() end
    cb({ ok = ok == true })
end)

RegisterNUICallback('close', function(_, cb) closePage() cb('ok') end)
RegisterNUICallback('vantaAccent', function(_, cb) cb({ accent = exports['vanta-core']:GetUIAccent() }) end)

-- A car the server just handed over: the client that owns it puts the paint and mods on
RegisterNetEvent('vanta-vehiclesales:client:Prepare', function(netId, props)
    if type(props) ~= 'table' then return end
    local timeout = GetGameTimer() + 5000
    while not NetworkDoesEntityExistWithNetworkId(netId) do
        if GetGameTimer() > timeout then return end
        Wait(10)
    end
    local vehicle = NetToVeh(netId)
    if vehicle == 0 or not control(vehicle) then return end
    Core.Functions.SetVehicleProperties(vehicle, props)
    SetVehicleEngineOn(vehicle, true, true, false)
end)

-- ── Blips ──────────────────────────────────────────────────────────────────

CreateThread(function()
    for _, zone in pairs(Config.Zones) do
        local blip = AddBlipForCoord(zone.SellVehicle.x, zone.SellVehicle.y, zone.SellVehicle.z)
        SetBlipSprite(blip, 326)
        SetBlipDisplay(blip, 4)
        SetBlipScale(blip, 0.75)
        SetBlipAsShortRange(blip, true)
        SetBlipColour(blip, 3)
        BeginTextCommandSetBlipName('STRING')
        AddTextComponentSubstringPlayerName(Lang:t('info.used_vehicle_lot'))
        EndTextCommandSetBlipName(blip)
    end
end)

-- ── Near a lot: dress the cars on display, targets and prompts ─────────────

local function nearLot(pos)
    for name, zone in pairs(Config.Zones) do
        if #(pos - vector3(zone.SellVehicle.x, zone.SellVehicle.y, zone.SellVehicle.z)) < 150.0 then return name, zone end
    end
end

local function displayed()
    local list = {}
    for _, l in ipairs(listings) do
        if l.netId and NetworkDoesEntityExistWithNetworkId(l.netId) then
            local veh = NetToVeh(l.netId)
            if veh ~= 0 and DoesEntityExist(veh) then list[#list + 1] = { listing = l, entity = veh } end
        end
    end
    return list
end

-- Paint, mods and the target option, for each car on display that exists here
CreateThread(function()
    while true do
        local wait = 3000
        if LocalPlayer.state.isLoggedIn and nearLot(GetEntityCoords(PlayerPedId())) then
            wait = 1000
            for _, d in ipairs(displayed()) do
                local veh = d.entity
                local sale = Entity(veh).state.vantaSale
                if not dressed[veh] and sale and type(sale.props) == 'table' and NetworkHasControlOfEntity(veh) then
                    Core.Functions.SetVehicleProperties(veh, sale.props)
                    SetEntityInvincible(veh, true)
                    SetVehicleDoorsLocked(veh, 2)
                    dressed[veh] = true
                end
                if Config.UseTarget and targeted[d.listing.netId] ~= veh and GetResourceState('vanta-target') == 'started' then
                    local id = d.listing.id
                    exports['vanta-target']:AddTargetEntity(veh, {
                        options = { { icon = 'fas fa-car', label = Lang:t('menu.view_contract'), action = function() openContract(id) end } },
                        distance = 3.0,
                    })
                    targeted[d.listing.netId] = veh
                end
            end
        end
        Wait(wait)
    end
end)

-- [E] prompts: the sell point (while driving), and the cars on display (on foot, without vanta-target)
CreateThread(function()
    local shown = nil
    while true do
        local wait = 500
        local text, action
        local ped = PlayerPedId()
        local pos = GetEntityCoords(ped)
        local _, zone = nearLot(pos)
        if zone and LocalPlayer.state.isLoggedIn and not pageOpen then
            local veh = GetVehiclePedIsIn(ped, false)
            if veh ~= 0 and GetPedInVehicleSeat(veh, -1) == ped
                and #(pos - vector3(zone.SellVehicle.x, zone.SellVehicle.y, zone.SellVehicle.z)) < 3.5 then
                text, action = Lang:t('menu.interaction'), openSell
            elseif veh == 0 and not Config.UseTarget then
                for _, d in ipairs(displayed()) do
                    if #(pos - GetEntityCoords(d.entity)) < 3.0 then
                        local id = d.listing.id
                        text, action = Lang:t('menu.view_contract_int'), function() openContract(id) end
                        break
                    end
                end
            end
            wait = 100
        end
        if text then
            if shown ~= text then
                shown = text
                exports['vanta-core']:DrawText(text, 'left')
            end
            if IsControlJustPressed(0, 38) then CreateThread(action) end
            wait = 0
        elseif shown then
            shown = nil
            exports['vanta-core']:HideText()
        end
        Wait(wait)
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    if pageOpen then SetNuiFocus(false, false) end
    exports['vanta-core']:HideText()
end)
