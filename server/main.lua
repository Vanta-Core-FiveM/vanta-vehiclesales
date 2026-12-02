-- vanta-vehiclesales server: the used car lots. Every check is made here; a client only asks to list the car
-- it's driving (with a price and a description), to see a contract, to buy, to take its own car back, or to
-- sell to the lot.
--
-- The car itself stays in vanta-garages' player_vehicles. While it's listed, its row belongs to
-- Config.LotOwner (not a real citizen), so no garage, phone app or depot can hand it out. Buying moves the
-- row to the buyer with one UPDATE that only matches while the car is still held by the lot and listed.

Core = exports['vanta-core']:GetCoreObject()

local Sales = {}
VehicleSales = Sales -- for the tests

local Listings = {}   -- [id] = { id, plate, zone, spot, seller, seller_name, seller_phone, model, price, description, mods, entity }
local Busy = {}       -- [plate] = true while something is changing that car
local lastAction = {} -- [src] = ms
Sales.Ready = false

local function now() return GetGameTimer() end

local function notify(src, key, kind, subs)
    Core.Functions.Notify(src, Lang:t(key, subs), kind or 'primary')
end

function Sales.Plate(plate)
    if type(plate) ~= 'string' then return nil end
    plate = plate:gsub('^%s+', ''):gsub('%s+$', ''):upper()
    return plate ~= '' and plate or nil
end

local function rate(src)
    local t = now()
    if lastAction[src] and t - lastAction[src] < 1500 then return false end
    lastAction[src] = t
    return true
end

local function decode(text)
    if type(text) ~= 'string' or text == '' then return {} end
    local ok, value = pcall(json.decode, text)
    return ok and type(value) == 'table' and value or {}
end

local function started(res) return GetResourceState(res) == 'started' end

local function keys(fn, src, plate)
    for _, res in ipairs({ 'vanta-vehiclekeys', 'qb-vehiclekeys' }) do
        if started(res) then
            pcall(function() exports[res][fn](exports[res], src, plate) end)
            return
        end
    end
end

local function modelLabel(model)
    local v = Core.Shared.Vehicles[model]
    return v and ((v.brand and v.brand ~= '' and (v.brand .. ' ') or '') .. (v.name or model)) or model
end

local function near(src, coords, distance)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 then return false end
    return #(GetEntityCoords(ped) - vector3(coords.x, coords.y, coords.z)) <= distance
end

--- The lot the player is at (by its sell point), if any.
local function zoneAt(src, distance)
    for name, zone in pairs(Config.Zones) do
        if near(src, zone.SellVehicle, distance) then return name, zone end
    end
end

--- The vehicle src is driving, with its plate (read off the vehicle, never taken from the client).
local function driving(src)
    local ped = GetPlayerPed(src)
    local veh = ped and ped ~= 0 and GetVehiclePedIsIn(ped, false) or 0
    if veh == 0 then return nil, 'not_in_veh' end
    if GetPedInVehicleSeat(veh, -1) ~= ped then return nil, 'not_driver' end
    local plate = Sales.Plate(GetVehicleNumberPlateText(veh))
    if not plate then return nil, 'not_your_vehicle' end
    return veh, plate
end

local function modelMatches(veh, row)
    local model = GetEntityModel(veh)
    if row.vehicle and joaat(row.vehicle) == model then return true end
    local hash = tonumber(row.hash)
    return hash ~= nil and hash % 4294967296 == model % 4294967296
end

--- The asking price, if it's a whole number within the limits.
function Sales.ValidPrice(price, model)
    price = tonumber(price)
    if not price or price ~= price or price ~= math.floor(price) then return nil end
    if price < Config.Price.min or price > Config.Price.max then return nil end
    local shop = Core.Shared.Vehicles[model]
    local ratio = Config.Price.maxOfShopPrice or 0
    if ratio > 0 and shop and tonumber(shop.price) and price > math.floor(shop.price * ratio) then return nil end
    return price
end

local function maxPrice(model)
    local shop = Core.Shared.Vehicles[model]
    local ratio = Config.Price.maxOfShopPrice or 0
    if ratio > 0 and shop and tonumber(shop.price) then return math.min(Config.Price.max, math.floor(shop.price * ratio)) end
    return Config.Price.max
end

local function cleanText(text)
    if type(text) ~= 'string' then return '' end
    text = text:gsub('[%c]', ' '):gsub('^%s+', ''):gsub('%s+$', '')
    return text:sub(1, Config.DescriptionLength)
end

-- ── Cars on display (spawned and removed by the server) ────────────────────

local function displayPlate(id) return ('LOT%05d'):format(id % 100000) end

local function despawn(l)
    if l.entity and DoesEntityExist(l.entity) then DeleteEntity(l.entity) end
    l.entity = nil
end

local function spawn(l)
    despawn(l)
    local zone = Config.Zones[l.zone]
    local spot = zone and zone.VehicleSpots[l.spot]
    if not spot then return end
    local shared = Core.Shared.Vehicles[l.model]
    local veh = CreateVehicleServerSetter(joaat(l.model), shared and shared.type or 'automobile', spot.x, spot.y, spot.z, spot.w)
    local t = 0
    while not DoesEntityExist(veh) and t < 100 do Wait(10) t = t + 1 end
    if not DoesEntityExist(veh) then return end
    -- a lot plate, not the real one: nobody's keys fit it and it doesn't look like the owned car is out
    SetVehicleNumberPlateText(veh, displayPlate(l.id))
    SetVehicleDoorsLocked(veh, 2)
    FreezeEntityPosition(veh, true)
    local props = decode(l.mods)
    props.plate = displayPlate(l.id)
    -- the client that owns the entity applies the paint and mods (and makes it invincible)
    Entity(veh).state:set('vantaSale', { id = l.id, props = props }, true)
    l.entity = veh
end

local function changed() TriggerClientEvent('vanta-vehiclesales:client:Refresh', -1) end

local function freeSpot(zoneName)
    local zone = Config.Zones[zoneName]
    local used = {}
    for _, l in pairs(Listings) do if l.zone == zoneName then used[l.spot] = true end end
    for i = 1, #zone.VehicleSpots do if not used[i] then return i end end
    return nil
end

--- Every listing, for the clients (no citizen ids).
function Sales.List(src)
    local cid = Core.Functions.GetPlayer(src) and Core.Functions.GetPlayer(src).PlayerData.citizenid
    local list = {}
    for _, l in pairs(Listings) do
        list[#list + 1] = { id = l.id, zone = l.zone, spot = l.spot, mine = l.seller == cid,
            netId = l.entity and DoesEntityExist(l.entity) and NetworkGetNetworkIdFromEntity(l.entity) or nil }
    end
    return list
end

-- ── Loading ────────────────────────────────────────────────────────────────

function Sales.Load()
    Listings = {}
    local rows = MySQL.query.await([[SELECT l.*, pv.mods, pv.citizenid AS holder FROM vehiclesales_listings l
        LEFT JOIN player_vehicles pv ON pv.plate = l.plate]]) or {}
    for _, row in ipairs(rows) do
        -- a listing whose car the lot no longer holds (an admin moved it, or a crash mid-sale) is dropped
        if row.holder ~= Config.LotOwner or not Config.Zones[row.zone] then
            MySQL.query.await('DELETE FROM vehiclesales_listings WHERE id = ?', { row.id })
        else
            row.holder = nil
            Listings[row.id] = row
        end
    end
    for _, l in pairs(Listings) do spawn(l) end
    Sales.Ready = true
end

--- Puts back any car on display that was deleted or pushed off its spot. Returns true if one was.
function Sales.Respawn()
    local any = false
    for _, l in pairs(Listings) do
        local spot = Config.Zones[l.zone].VehicleSpots[l.spot]
        if spot and (not l.entity or not DoesEntityExist(l.entity) or #(GetEntityCoords(l.entity) - vector3(spot.x, spot.y, spot.z)) > 3.0) then
            spawn(l)
            any = true
        end
    end
    return any
end

CreateThread(function()
    local ok, err = exports['vanta-core']:ExecuteSqlFile(GetCurrentResourceName(), 'schema.sql')
    if not ok then print(('^1vanta-vehiclesales: database setup failed: %s^0'):format(tostring(err))) return end
    Sales.Load()
    changed()
    -- cars on display that were deleted or pushed off their spot come back
    while true do
        Wait(30000)
        if Sales.Respawn() then changed() end
    end
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    for _, l in pairs(Listings) do despawn(l) end
end)

-- ── Selling: putting a car on the lot ──────────────────────────────────────

--- What the sell page shows for the car src is driving at a lot, or nil and why not.
function Sales.SellInfo(src)
    local zoneName = zoneAt(src, Config.SellDistance)
    if not zoneName then return nil, 'too_far' end
    local veh, plate = driving(src)
    if not veh then return nil, plate end
    local Player = Core.Functions.GetPlayer(src)
    local row = Player and MySQL.single.await('SELECT * FROM player_vehicles WHERE plate = ? AND citizenid = ? LIMIT 1', { plate, Player.PlayerData.citizenid })
    if not row or not modelMatches(veh, row) then return nil, 'not_your_vehicle' end
    local shop = Core.Shared.Vehicles[row.vehicle]
    local financed = (tonumber(row.balance) or 0) > 0
    return {
        plate = plate, model = modelLabel(row.vehicle), business = Config.Zones[zoneName].BusinessName,
        min = Config.Price.min, max = maxPrice(row.vehicle), share = Config.SellerShare, financed = financed,
        canList = not financed or Config.AllowFinanced, maxDescription = Config.DescriptionLength,
        sellBack = Config.SellBack.enabled and not financed and shop and math.floor((tonumber(shop.price) or 0) * Config.SellBack.share) or nil,
    }
end

local function list(src, Player, zoneName, veh, plate, price, description)
    local cid = Player.PlayerData.citizenid
    local row = MySQL.single.await('SELECT * FROM player_vehicles WHERE plate = ? AND citizenid = ? LIMIT 1', { plate, cid })
    -- a fake plate on another car: the model must be the one in the database
    if not row or not modelMatches(veh, row) then return false, 'not_your_vehicle' end
    if (tonumber(row.balance) or 0) > 0 and not Config.AllowFinanced then return false, 'finish_payments' end
    if tonumber(row.state) ~= 0 then return false, 'not_out' end
    for _, l in pairs(Listings) do if l.plate == plate then return false, 'already_listed' end end
    local mine = 0
    for _, l in pairs(Listings) do if l.seller == cid then mine = mine + 1 end end
    if mine >= Config.MaxListingsPerPlayer then return false, 'too_many' end
    price = Sales.ValidPrice(price, row.vehicle)
    if not price then return false, 'bad_price', { min = Config.Price.min, max = maxPrice(row.vehicle) } end
    local spot = freeSpot(zoneName)
    if not spot then return false, 'no_space_on_lot' end

    local info = Player.PlayerData.charinfo or {}
    local l = { plate = plate, zone = zoneName, spot = spot, seller = cid, seller_name = ('%s %s'):format(info.firstname or '', info.lastname or ''),
        seller_phone = info.phone and tostring(info.phone) or nil, model = row.vehicle, price = price, description = cleanText(description), mods = row.mods }
    local ok, id = pcall(MySQL.insert.await, 'INSERT INTO vehiclesales_listings (plate, zone, spot, seller, seller_name, seller_phone, model, price, description) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        { plate, zoneName, spot, cid, l.seller_name, l.seller_phone, l.model, price, l.description })
    if not ok or not id then return false, 'failed' end
    -- the lot takes the car: only if the seller still owns it and it's still out
    local moved = MySQL.update.await('UPDATE player_vehicles SET citizenid = ?, state = 1, garage = NULL, depotprice = 0 WHERE plate = ? AND citizenid = ? AND state = 0',
        { Config.LotOwner, plate, cid })
    if moved ~= 1 then
        MySQL.query.await('DELETE FROM vehiclesales_listings WHERE id = ?', { id })
        return false, 'failed'
    end
    l.id = id
    Listings[id] = l
    DeleteEntity(veh)
    keys('RemoveKeys', src, plate) -- the seller's keys go with the car
    spawn(l)
    TriggerEvent('qb-log:server:CreateLog', 'vehicleshop', 'Vehicle for sale', 'red', ('**%s** (%s) listed %s (%s) for $%d'):format(GetPlayerName(src), cid, l.model, plate, price))
    return true, price
end

--- Lists the car src is driving at the lot it's at. price/description come from the client and are checked.
function Sales.ListVehicle(src, price, description)
    if not Sales.Ready then return false end
    if not rate(src) then notify(src, 'error.slow_down', 'error') return false end
    local Player = Core.Functions.GetPlayer(src)
    if not Player then return false end
    local zoneName = zoneAt(src, Config.SellDistance)
    if not zoneName then notify(src, 'error.too_far', 'error') return false end
    local veh, plate = driving(src)
    if not veh then notify(src, 'error.' .. plate, 'error') return false end
    if Busy[plate] then return false end
    Busy[plate] = true
    local ok, done, err, subs = pcall(list, src, Player, zoneName, veh, plate, price, description)
    Busy[plate] = nil
    if not ok then print(('^1vanta-vehiclesales: listing %s failed: %s^0'):format(plate, tostring(done))) done, err = false, 'failed' end
    if not done then notify(src, 'error.' .. err, 'error', subs) return false end
    notify(src, 'success.car_up_for_sale', 'success', { value = err })
    changed()
    return true
end

-- ── Selling straight to the lot ────────────────────────────────────────────

local function sellBack(src, Player, veh, plate)
    local cid = Player.PlayerData.citizenid
    local row = MySQL.single.await('SELECT * FROM player_vehicles WHERE plate = ? AND citizenid = ? LIMIT 1', { plate, cid })
    if not row or not modelMatches(veh, row) then return false, 'not_your_vehicle' end
    if (tonumber(row.balance) or 0) > 0 then return false, 'finish_payments' end
    if tonumber(row.state) ~= 0 then return false, 'not_out' end
    local shop = Core.Shared.Vehicles[row.vehicle]
    local payout = shop and math.floor((tonumber(shop.price) or 0) * Config.SellBack.share) or 0
    if payout <= 0 then return false, 'no_sell_back' end
    local gone = MySQL.update.await('DELETE FROM player_vehicles WHERE plate = ? AND citizenid = ? AND state = 0 AND balance <= 0', { plate, cid })
    if gone ~= 1 then return false, 'failed' end
    DeleteEntity(veh)
    keys('RemoveKeys', src, plate)
    Player.Functions.AddMoney('bank', payout, 'vanta-vehiclesales:sell-back')
    TriggerEvent('qb-log:server:CreateLog', 'vehicleshop', 'Sold back', 'red', ('**%s** (%s) sold %s (%s) to the lot for $%d'):format(GetPlayerName(src), cid, row.vehicle, plate, payout))
    return true, payout
end

function Sales.SellBack(src)
    if not Sales.Ready or not Config.SellBack.enabled then return false end
    if not rate(src) then notify(src, 'error.slow_down', 'error') return false end
    local Player = Core.Functions.GetPlayer(src)
    if not Player then return false end
    if not zoneAt(src, Config.SellDistance) then notify(src, 'error.too_far', 'error') return false end
    local veh, plate = driving(src)
    if not veh then notify(src, 'error.' .. plate, 'error') return false end
    if Busy[plate] then return false end
    Busy[plate] = true
    local ok, done, value = pcall(sellBack, src, Player, veh, plate)
    Busy[plate] = nil
    if not ok then print(('^1vanta-vehiclesales: selling back %s failed: %s^0'):format(plate, tostring(done))) done, value = false, 'failed' end
    if not done then notify(src, 'error.' .. value, 'error') return false end
    notify(src, 'success.sold_car_for_price', 'success', { value = value })
    return true
end

-- ── Buying ─────────────────────────────────────────────────────────────────

local function atListing(src, l)
    local spot = Config.Zones[l.zone].VehicleSpots[l.spot]
    return near(src, spot, Config.ViewDistance)
end

--- A car's contract, for someone standing next to it.
function Sales.Contract(src, id)
    local l = Listings[tonumber(id)]
    if not l then notify(src, 'error.not_for_sale', 'error') return nil end
    if not atListing(src, l) then notify(src, 'error.too_far', 'error') return nil end
    local Player = Core.Functions.GetPlayer(src)
    return {
        id = l.id, business = Config.Zones[l.zone].BusinessName, model = modelLabel(l.model), plate = l.plate,
        price = l.price, description = l.description, seller = l.seller_name, mine = Player ~= nil and Player.PlayerData.citizenid == l.seller,
    }
end

local function takeMoney(Player, price)
    for _, account in ipairs(Config.PayAccounts) do
        if Player.Functions.RemoveMoney(account, price, 'vanta-vehiclesales:bought') then return account end
    end
    return nil
end

-- Pays the seller, online or not
local function paySeller(l, amount)
    local Seller = Core.Functions.GetPlayerByCitizenId(l.seller)
    if Seller then
        Seller.Functions.AddMoney('bank', amount, 'vanta-vehiclesales:sold')
        notify(Seller.PlayerData.source, 'success.vehicle_sold', 'success', { model = modelLabel(l.model), value = amount })
    else
        -- one atomic update of the saved money, so nothing else saving the row can lose it
        MySQL.update.await("UPDATE players SET money = JSON_SET(money, '$.bank', CAST(JSON_EXTRACT(money, '$.bank') AS SIGNED) + ?) WHERE citizenid = ?",
            { amount, l.seller })
    end
    if Config.TextSeller and l.seller_phone and started('vanta-phone') then
        pcall(function() exports['vanta-phone']:SendText(Config.LotNumber, l.seller_phone, Lang:t('mail.message', { model = modelLabel(l.model), value = amount })) end)
    end
end

-- Gives the car to `owner` (moving it from the lot) and spawns it next to them with keys
local function handOver(src, Player, l)
    local zone = Config.Zones[l.zone]
    local moved = MySQL.update.await([[UPDATE player_vehicles SET citizenid = ?, license = ?, state = 0, garage = NULL, depotprice = 0
        WHERE plate = ? AND citizenid = ? AND EXISTS (SELECT 1 FROM vehiclesales_listings WHERE id = ? AND plate = ?)]],
        { Player.PlayerData.citizenid, Player.PlayerData.license, l.plate, Config.LotOwner, l.id, l.plate })
    if moved ~= 1 then return false end
    MySQL.query.await('DELETE FROM vehiclesales_listings WHERE id = ?', { l.id })
    Listings[l.id] = nil
    despawn(l)

    local veh = Core.Functions.SpawnVehicle(src, l.model, zone.BuyVehicle, true)
    if veh and veh ~= 0 and DoesEntityExist(veh) then
        SetVehicleNumberPlateText(veh, l.plate)
        keys('GiveKeys', src, l.plate)
        if started('vanta-garages') then pcall(function() exports['vanta-garages']:TrackVehicle(l.plate, veh) end) end
        local props = decode(l.mods)
        props.plate = l.plate
        local owner = NetworkGetEntityOwner(veh)
        if not owner or owner <= 0 then owner = src end
        TriggerClientEvent('vanta-vehiclesales:client:Prepare', owner, NetworkGetNetworkIdFromEntity(veh), props)
    end
    -- if the spawn failed the car is still theirs: it's out (state 0), so it shows up at the depot
    return true
end

local function buy(src, Player, l)
    if Player.PlayerData.citizenid == l.seller then return false, 'own_listing' end
    local paid = takeMoney(Player, l.price)
    if not paid then return false, 'not_enough_money' end
    if not handOver(src, Player, l) then
        Player.Functions.AddMoney(paid, l.price, 'vanta-vehiclesales:refund')
        return false, 'not_for_sale'
    end
    paySeller(l, math.floor(l.price * Config.SellerShare))
    TriggerEvent('qb-log:server:CreateLog', 'vehicleshop', 'Bought', 'green', ('**%s** (%s) bought %s (%s) for $%d from %s'):format(GetPlayerName(src), Player.PlayerData.citizenid, l.model, l.plate, l.price, l.seller))
    return true
end

--- Buys listing `id` for src, who must be next to it. Money first, then the car.
function Sales.Buy(src, id)
    if not Sales.Ready then return false end
    if not rate(src) then notify(src, 'error.slow_down', 'error') return false end
    local Player = Core.Functions.GetPlayer(src)
    local l = Listings[tonumber(id)]
    if not Player or not l then notify(src, 'error.not_for_sale', 'error') return false end
    if not atListing(src, l) then notify(src, 'error.too_far', 'error') return false end
    if Busy[l.plate] then notify(src, 'error.not_for_sale', 'error') return false end
    Busy[l.plate] = true
    local ok, done, err = pcall(buy, src, Player, l)
    Busy[l.plate] = nil
    if not ok then print(('^1vanta-vehiclesales: buying %s failed: %s^0'):format(l.plate, tostring(done))) done, err = false, 'failed' end
    if not done then notify(src, 'error.' .. err, 'error') return false end
    notify(src, 'success.vehicle_bought', 'success')
    changed()
    return true
end

--- The seller takes their own car back off the lot.
function Sales.TakeBack(src, id)
    if not Sales.Ready then return false end
    if not rate(src) then notify(src, 'error.slow_down', 'error') return false end
    local Player = Core.Functions.GetPlayer(src)
    local l = Listings[tonumber(id)]
    if not Player or not l then notify(src, 'error.not_for_sale', 'error') return false end
    if l.seller ~= Player.PlayerData.citizenid then notify(src, 'error.not_your_vehicle', 'error') return false end
    if not atListing(src, l) then notify(src, 'error.too_far', 'error') return false end
    if Busy[l.plate] then return false end
    Busy[l.plate] = true
    local ok, done = pcall(handOver, src, Player, l)
    Busy[l.plate] = nil
    if not ok or not done then notify(src, 'error.failed', 'error') return false end
    notify(src, 'success.vehicle_returned', 'success')
    changed()
    return true
end

-- ── Events ─────────────────────────────────────────────────────────────────

Core.Functions.CreateCallback('vanta-vehiclesales:server:Listings', function(source, cb) cb(Sales.List(source)) end)
Core.Functions.CreateCallback('vanta-vehiclesales:server:SellInfo', function(source, cb)
    local info, err = Sales.SellInfo(source)
    if not info then notify(source, 'error.' .. err, 'error') end
    cb(info)
end)
Core.Functions.CreateCallback('vanta-vehiclesales:server:Contract', function(source, cb, id) cb(Sales.Contract(source, id)) end)
Core.Functions.CreateCallback('vanta-vehiclesales:server:List', function(source, cb, price, description) cb(Sales.ListVehicle(source, price, description)) end)
Core.Functions.CreateCallback('vanta-vehiclesales:server:SellBack', function(source, cb) cb(Sales.SellBack(source)) end)
Core.Functions.CreateCallback('vanta-vehiclesales:server:Buy', function(source, cb, id) cb(Sales.Buy(source, id)) end)
Core.Functions.CreateCallback('vanta-vehiclesales:server:TakeBack', function(source, cb, id) cb(Sales.TakeBack(source, id)) end)

AddEventHandler('playerDropped', function() lastAction[source] = nil end)
