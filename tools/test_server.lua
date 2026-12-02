-- Tests for vanta-vehiclesales's server, run with stock Lua 5.4 against fake natives, a fake Vanta Core and a
-- small fake of the two tables it touches. Usage (from the repo root): lua tools/test_server.lua
local failures, passes = 0, 0
local realPrint = print
local function check(name, cond, detail)
    if cond then passes = passes + 1 else
        failures = failures + 1
        realPrint('FAIL ' .. name .. (detail ~= nil and (': ' .. tostring(detail)) or ''))
    end
end
print = function() end

local function loadFile(path)
    local f = assert(io.open(path, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')"):gsub('([%w_%.%[%]\'"]+)%s*([%+%-%*/])=%s*', '%1 = %1 %2 ')
    f:close()
    assert(load(src, '@' .. path, 't', _G))()
end

-- ── natives ──
local V = {}
V.__sub = function(a, b) return setmetatable({ x = a.x - b.x, y = a.y - b.y, z = a.z - b.z }, V) end
V.__len = function(v) return math.sqrt(v.x * v.x + v.y * v.y + v.z * v.z) end
function vector3(x, y, z) return setmetatable({ x = x, y = y, z = z }, V) end
function vector4(x, y, z, w) return setmetatable({ x = x, y = y, z = z, w = w }, V) end
function joaat(s) local h = 0 for i = 1, #s do h = (h * 31 + s:lower():byte(i)) % 4294967296 end return h end
local now = 0
function GetGameTimer() return now end
function GetConvar(_, d) return d end
function CreateThread() end
function Wait() end
local started = { ['vanta-vehiclekeys'] = true, ['vanta-garages'] = true, ['vanta-phone'] = true }
function GetResourceState(name) return started[name] and 'started' or 'missing' end
function GetPlayerName(src) return 'P' .. tostring(src) end
json = {
    encode = function(t) local parts = {} for k, v in pairs(t) do parts[#parts + 1] = k .. '=' .. tostring(v) end table.sort(parts) return table.concat(parts, ';') end,
    decode = function(s) local t = {} for k, v in s:gmatch('([^=;]+)=([^;]*)') do t[k] = tonumber(v) or v end return t end,
}

local ents, nextEnt = {}, 5000
local function newEnt(e) nextEnt = nextEnt + 1 ents[nextEnt] = e return nextEnt end
function DoesEntityExist(e) return ents[e] ~= nil end
function DeleteEntity(e) ents[e] = nil end
function GetEntityCoords(e) return ents[e].coords end
function GetEntityModel(e) return ents[e].model end
function GetVehicleNumberPlateText(e) return ents[e].plate end
function SetVehicleNumberPlateText(e, p) ents[e].plate = p end
function SetVehicleDoorsLocked(e, s) ents[e].locked = s end
function FreezeEntityPosition(e, f) ents[e].frozen = f end
function GetPedInVehicleSeat(e, seat) return ents[e].seats[seat] or 0 end
function GetVehiclePedIsIn(ped) for id, e in pairs(ents) do if e.seats then for _, p in pairs(e.seats) do if p == ped then return id end end end end return 0 end
function NetworkGetNetworkIdFromEntity(e) return e end
function NetworkGetEntityOwner(e) return ents[e] and ents[e].owner or -1 end
function CreateVehicleServerSetter(model, kind, x, y, z, w) return newEnt({ model = model, kind = kind, coords = vector3(x, y, z), seats = {}, display = true }) end
local states = {}
function Entity(e)
    states[e] = states[e] or {}
    local s = states[e]
    return { state = setmetatable({ set = function(_, k, v) s[k] = v end }, { __index = s }) }
end

local peds = {}
function GetPlayerPed(src) return peds[src] and (1000 + src) or 0 end
local pedEnt = setmetatable({}, { __index = function(_, k) return nil end })
local _GetEntityCoords = GetEntityCoords
function GetEntityCoords(e) if e > 1000 and e < 2000 then return peds[e - 1000] end return _GetEntityCoords(e) end

local sent, logs = {}, {}
function TriggerClientEvent(name, target, ...) sent[#sent + 1] = { name = name, target = target, args = { ... } } end
function TriggerEvent(name, ...) if name == 'qb-log:server:CreateLog' then logs[#logs + 1] = { ... } end end
function RegisterNetEvent() end
function AddEventHandler() end

-- ── fake database ──
local DB = { vehicles = {}, listings = {}, nextListing = 1, players = {} }
local function vehicleRow(plate) return DB.vehicles[plate] end
local function listingWhere(id, plate) local l = DB.listings[id] return l and (plate == nil or l.plate == plate) end
MySQL = {
    query = { await = function(sql, p)
        if sql:find('SELECT l%.%*') then
            local rows = {}
            for _, l in pairs(DB.listings) do
                local r = {} for k, v in pairs(l) do r[k] = v end
                local pv = DB.vehicles[l.plate]
                r.mods, r.holder = pv and pv.mods, pv and pv.citizenid
                rows[#rows + 1] = r
            end
            return rows
        elseif sql:find('^DELETE FROM vehiclesales_listings WHERE id = %?') then
            DB.listings[p[1]] = nil
            return { affectedRows = 1 }
        end
        error('unexpected query: ' .. sql)
    end },
    single = { await = function(sql, p)
        if sql:find('FROM player_vehicles WHERE plate = %? AND citizenid = %?') then
            local r = DB.vehicles[p[1]]
            return r and r.citizenid == p[2] and r or nil
        end
        error('unexpected single: ' .. sql)
    end },
    insert = { await = function(sql, p)
        if sql:find('INSERT INTO vehiclesales_listings') then
            for _, l in pairs(DB.listings) do
                if l.plate == p[1] then error('Duplicate entry plate') end
                if l.zone == p[2] and l.spot == p[3] then error('Duplicate entry zone_spot') end
            end
            local id = DB.nextListing
            DB.nextListing = id + 1
            DB.listings[id] = { id = id, plate = p[1], zone = p[2], spot = p[3], seller = p[4], seller_name = p[5], seller_phone = p[6], model = p[7], price = p[8], description = p[9] }
            return id
        end
        error('unexpected insert: ' .. sql)
    end },
    update = { await = function(sql, p)
        if sql:find('^UPDATE player_vehicles SET citizenid = %?, state = 1') then -- listing: the lot takes it
            local r = vehicleRow(p[2])
            if r and r.citizenid == p[3] and r.state == 0 then r.citizenid, r.state, r.garage, r.depotprice = p[1], 1, nil, 0 return 1 end
            return 0
        elseif sql:find('^UPDATE player_vehicles SET citizenid = %?, license = %?, state = 0') then -- handing over
            local r = vehicleRow(p[3])
            if r and r.citizenid == p[4] and listingWhere(p[5], p[6]) then
                r.citizenid, r.license, r.state, r.garage, r.depotprice = p[1], p[2], 0, nil, 0
                return 1
            end
            return 0
        elseif sql:find('^DELETE FROM player_vehicles') then
            local r = vehicleRow(p[1])
            if r and r.citizenid == p[2] and r.state == 0 and (not sql:find('balance <= 0') or (r.balance or 0) <= 0) then DB.vehicles[p[1]] = nil return 1 end
            return 0
        elseif sql:find('^UPDATE players SET money = JSON_SET') then
            local pl = DB.players[p[2]]
            if pl then pl.bank = pl.bank + p[1] return 1 end
            return 0
        end
        error('unexpected update: ' .. sql)
    end },
}

-- ── fake core, keys, garages, phone ──
local players, byCid, callbacks, notes = {}, {}, {}, {}
local keysHeld, tracked, texts = {}, {}, {}
local Core = {
    Functions = {},
    Shared = { Vehicles = {
        blista = { model = 'blista', name = 'Blista', brand = 'Dinka', price = 13000, type = 'automobile' },
        zentorno = { model = 'zentorno', name = 'Zentorno', brand = 'Pegassi', price = 725000, type = 'automobile' },
    } },
}
function Core.Functions.GetPlayer(id) return players[id] end
function Core.Functions.GetPlayerByCitizenId(cid) return byCid[cid] end
function Core.Functions.Notify(id, text, kind) notes[#notes + 1] = { id = id, text = text, kind = kind } end
function Core.Functions.CreateCallback(name, fn) callbacks[name] = fn end
function Core.Functions.SpawnVehicle(src, model, coords)
    local veh = newEnt({ model = joaat(model), coords = vector3(coords.x, coords.y, coords.z), seats = { [-1] = 1000 + src }, owner = src })
    return veh
end
exports = setmetatable({}, {
    __call = function() end,
    __index = function(_, name)
        if name == 'vanta-core' then return { GetCoreObject = function() return Core end, ExecuteSqlFile = function() return true end } end
        if name == 'vanta-vehiclekeys' then return {
            GiveKeys = function(_, src, plate) keysHeld[src] = keysHeld[src] or {} keysHeld[src][plate] = true end,
            RemoveKeys = function(_, src, plate) if keysHeld[src] then keysHeld[src][plate] = nil end end,
        } end
        if name == 'vanta-garages' then return { TrackVehicle = function(_, plate, veh) tracked[plate] = veh end } end
        if name == 'vanta-phone' then return { SendText = function(_, from, to, text) texts[#texts + 1] = { from = from, to = to, text = text } end } end
    end,
})

local function join(id, pos, money)
    peds[id] = pos
    local p = { PlayerData = { source = id, citizenid = 'C' .. id, license = 'license:' .. id, money = { bank = money or 0, cash = 0 },
        charinfo = { firstname = 'First' .. id, lastname = 'Last' .. id, phone = '555' .. id } }, Functions = {} }
    function p.Functions.RemoveMoney(acct, n)
        if n < 0 or p.PlayerData.money[acct] < n then return false end
        p.PlayerData.money[acct] = p.PlayerData.money[acct] - n
        return true
    end
    function p.Functions.AddMoney(acct, n) p.PlayerData.money[acct] = p.PlayerData.money[acct] + n return true end
    players[id], byCid[p.PlayerData.citizenid] = p, p
    return p
end
local function leave(id) byCid[players[id].PlayerData.citizenid] = nil players[id] = nil peds[id] = nil end

local function owned(plate, cid, model, extra)
    local r = { plate = plate, citizenid = cid, license = 'license:x', vehicle = model, hash = tostring(joaat(model)), mods = 'colour=7', state = 0, balance = 0, garage = 'pillboxgarage', depotprice = 0 }
    for k, v in pairs(extra or {}) do r[k] = v end
    DB.vehicles[plate] = r
    return r
end
local function car(plate, model, pos, driver)
    return newEnt({ model = joaat(model), plate = plate, coords = pos, seats = { [-1] = driver and (1000 + driver) or nil } })
end

local function cb(name, src, ...)
    local r
    callbacks[name](src, function(v) r = v end, ...)
    return r
end
local function lastNote(id) for i = #notes, 1, -1 do if notes[i].id == id then return notes[i] end end end
local function noted(id, key, subs) local n = lastNote(id) return n ~= nil and n.text == Lang:t(key, subs) end
local function tick() now = now + 2000 end

loadFile('../vanta-core/shared/locale.lua')
loadFile('locales/en.lua')
loadFile('config.lua')
loadFile('server/main.lua')
local S = VehicleSales
S.Load()

local zone = Config.Zones.SandyOccasions
local SELL = vector3(zone.SellVehicle.x, zone.SellVehicle.y, zone.SellVehicle.z + 1)
local SPOT1 = vector3(zone.VehicleSpots[1].x + 1, zone.VehicleSpots[1].y, zone.VehicleSpots[1].z)

local A = join(1, SELL, 0)
local B = join(2, SPOT1, 100000)
join(3, vector3(0, 0, 0), 10000000)

-- ── listing ──
owned('ABC123', 'C1', 'blista')
local veh = car('ABC123', 'blista', SELL, 1)
keysHeld[1] = { ABC123 = true }

check('a price below the minimum is refused (qb took any price, even a negative one)', not cb('vanta-vehiclesales:server:List', 1, -50000, 'x') and noted(1, 'error.bad_price', { min = Config.Price.min, max = 39000 }))
tick()
check('a price above the limit is refused', not cb('vanta-vehiclesales:server:List', 1, 39001, 'x'))
tick()
check('a price that isn\'t a whole number is refused', not cb('vanta-vehiclesales:server:List', 1, 1500.5, 'x'))
tick()
check('a price that isn\'t a number is refused', not cb('vanta-vehiclesales:server:List', 1, 'lots', 'x'))
tick()

-- not the owner / not driving / not at the lot
owned('NOTMINE', 'C3', 'blista')
local other = car('NOTMINE', 'blista', SELL, nil)
ents[veh].seats[-1] = nil
ents[other].seats[-1] = 1001
check('someone else\'s car can\'t be listed', not cb('vanta-vehiclesales:server:List', 1, 20000, 'x') and noted(1, 'error.not_your_vehicle') and DB.vehicles.NOTMINE.citizenid == 'C3')
ents[other].seats[-1] = nil
tick()
ents[other].seats[0] = 1001
check('you must be the driver', not cb('vanta-vehiclesales:server:List', 1, 20000, 'x') and noted(1, 'error.not_driver'))
ents[other].seats[0] = nil
tick()
check('you must be in a car', not cb('vanta-vehiclesales:server:List', 1, 20000, 'x') and noted(1, 'error.not_in_veh'))
ents[veh].seats[-1] = 1001
tick()
peds[1] = vector3(0, 0, 0)
check('you must be at the lot', not cb('vanta-vehiclesales:server:List', 1, 20000, 'x') and noted(1, 'error.too_far'))
peds[1] = SELL
tick()

-- a fake plate on a different model
local fake = car('ABC123', 'zentorno', SELL, nil)
ents[veh].seats[-1] = nil
ents[fake].seats[-1] = 1001
check('a fake plate on another model can\'t be listed', not cb('vanta-vehiclesales:server:List', 1, 20000, 'x') and noted(1, 'error.not_your_vehicle'))
ents[fake] = nil
ents[veh].seats[-1] = 1001
tick()

-- financed
DB.vehicles.ABC123.balance = 5000
check('a car with finance owing can\'t be listed', not cb('vanta-vehiclesales:server:List', 1, 20000, 'x') and noted(1, 'error.finish_payments'))
DB.vehicles.ABC123.balance = 0
tick()

-- the sell page
local info = cb('vanta-vehiclesales:server:SellInfo', 1)
check('the sell page shows the limits and the sell-back price', info and info.max == 39000 and info.sellBack == 6500 and info.canList)

local spam = ('a'):rep(1000) .. '\n<script>'
check('listing works', cb('vanta-vehiclesales:server:List', 1, 20000, spam) == true)
local l = DB.listings[1]
check('the listing is saved with the server\'s price', l and l.price == 20000 and l.plate == 'ABC123' and l.seller == 'C1' and l.model == 'blista')
check('the description is cut to length and has no control characters', #l.description == Config.DescriptionLength and not l.description:find('\n'))
check('the lot holds the car while it\'s listed (no garage can hand it out)', DB.vehicles.ABC123.citizenid == Config.LotOwner and DB.vehicles.ABC123.state == 1 and DB.vehicles.ABC123.garage == nil)
check('the mods stay the ones in the database (qb took them from the client)', DB.vehicles.ABC123.mods == 'colour=7')
check('the driven car is removed by the server', not DoesEntityExist(veh))
check('the seller\'s keys go with it', not keysHeld[1].ABC123)
local display = S.List(1)[1]
check('a car is put on display by the server, with a lot plate', display and display.mine and ents[display.netId] and ents[display.netId].plate == 'LOT00001' and ents[display.netId].frozen)
check('its paint comes from the database', states[display.netId].vantaSale.props.colour == 7 and states[display.netId].vantaSale.props.plate == 'LOT00001')
check('other players don\'t see it as theirs', S.List(2)[1].mine == false)
tick()
local veh2 = car('ABC123', 'blista', SELL, 1)
check('the same car can\'t be listed twice', not cb('vanta-vehiclesales:server:List', 1, 20000, 'x'))
ents[veh2] = nil

-- ── contracts ──
check('a contract needs you next to the car', cb('vanta-vehiclesales:server:Contract', 3, 1) == nil and noted(3, 'error.too_far'))
local c = cb('vanta-vehiclesales:server:Contract', 2, 1)
check('the contract shows the car, the price and the seller\'s name only', c and c.price == 20000 and c.seller == 'First1 Last1' and c.mine == false and c.seller_phone == nil and c.citizenid == nil)

-- ── buying ──
check('buying from far away is refused', not cb('vanta-vehiclesales:server:Buy', 3, 1) and DB.vehicles.ABC123.citizenid == Config.LotOwner)
B.PlayerData.money.bank = 1000
tick()
check('not enough money: nothing happens', not cb('vanta-vehiclesales:server:Buy', 2, 1) and noted(2, 'error.not_enough_money') and DB.vehicles.ABC123.citizenid == Config.LotOwner)
B.PlayerData.money.bank = 100000
tick()

-- the listing disappears between the check and the update (someone else bought it, an admin removed it)
local saved = DB.listings[1]
DB.listings[1] = nil
check('if the car is no longer listed when the update runs, the buyer gets their money back', not cb('vanta-vehiclesales:server:Buy', 2, 1) and B.PlayerData.money.bank == 100000 and DB.vehicles.ABC123.citizenid == Config.LotOwner)
DB.listings[1] = saved
tick()

check('buying works', cb('vanta-vehiclesales:server:Buy', 2, 1) == true)
check('the buyer paid the price', B.PlayerData.money.bank == 80000)
check('the car is the buyer\'s (one update on the same row: finance, mileage and status are kept)', DB.vehicles.ABC123.citizenid == 'C2' and DB.vehicles.ABC123.license == 'license:2' and DB.vehicles.ABC123.state == 0 and DB.vehicles.ABC123.mods == 'colour=7')
check('the seller is paid their share', A.PlayerData.money.bank == math.floor(20000 * Config.SellerShare))
check('the listing is gone', DB.listings[1] == nil and #S.List(2) == 0)
check('the car on display is removed', not DoesEntityExist(display.netId))
local bought
for id, e in pairs(ents) do if e.plate == 'ABC123' then bought = id end end
check('the bought car is spawned with its real plate', bought ~= nil)
check('the buyer gets keys from the server', keysHeld[2] and keysHeld[2].ABC123)
check('vanta-garages is told it\'s out', tracked.ABC123 == bought)
check('the mods are sent to the client that owns it', (function() for _, s in ipairs(sent) do if s.name == 'vanta-vehiclesales:client:Prepare' and s.args[1] == bought and s.args[2].colour == 7 then return true end end end)())
tick()
check('it can\'t be bought twice', not cb('vanta-vehiclesales:server:Buy', 2, 1) and B.PlayerData.money.bank == 80000)

-- ── offline seller, and your own listing ──
owned('ZEN001', 'C1', 'zentorno')
local zen = car('ZEN001', 'zentorno', SELL, 1)
now = now + 5000
check('a second listing', cb('vanta-vehiclesales:server:List', 1, 700000, 'fast') == true)
local zid = DB.nextListing - 1
check('it takes the next free spot', DB.listings[zid].spot == 1)
peds[1] = SPOT1
now = now + 5000
check('you can\'t buy your own car', not cb('vanta-vehiclesales:server:Buy', 1, zid) and noted(1, 'error.own_listing'))
check('the contract shows it as yours', cb('vanta-vehiclesales:server:Contract', 1, zid).mine == true)
leave(1)
DB.players.C1 = { bank = 50 }
peds[3] = SPOT1
check('buying from an offline seller', cb('vanta-vehiclesales:server:Buy', 3, zid) == true)
check('the offline seller is paid in the database', DB.players.C1.bank == 50 + math.floor(700000 * Config.SellerShare))
check('and gets a text', texts[#texts] and texts[#texts].to == '5551')
check('cash and bank: paid from bank first', players[3].PlayerData.money.bank == 10000000 - 700000)

-- ── taking your car back ──
A = join(1, SELL, 0)
owned('BACK01', 'C1', 'blista')
car('BACK01', 'blista', SELL, 1)
now = now + 5000
cb('vanta-vehiclesales:server:List', 1, 15000, '')
local bid = DB.nextListing - 1
peds[1] = SPOT1
now = now + 5000
check('someone else can\'t take it back', not cb('vanta-vehiclesales:server:TakeBack', 2, bid) and DB.vehicles.BACK01.citizenid == Config.LotOwner)
now = now + 5000
check('the seller takes it back', cb('vanta-vehiclesales:server:TakeBack', 1, bid) == true and DB.vehicles.BACK01.citizenid == 'C1' and DB.listings[bid] == nil)
check('with keys again', keysHeld[1].BACK01 == true)

-- ── the lot fills up ──
Config.MaxListingsPerPlayer = 100
peds[1] = SELL
for _, e in pairs(ents) do if e.seats and e.seats[-1] == 1001 then e.seats[-1] = nil end end -- out of the car taken back
local spots = #zone.VehicleSpots
for i = 1, spots + 1 do
    owned('FILL' .. i, 'C1', 'blista')
    local v = car('FILL' .. i, 'blista', SELL, 1)
    now = now + 5000
    cb('vanta-vehiclesales:server:List', 1, 10000, '')
    if ents[v] then ents[v] = nil end
end
check('no more listings than spots', #S.List(1) == spots and noted(1, 'error.no_space_on_lot'))
Config.MaxListingsPerPlayer = 3

-- ── restart: listings and cars on display come back ──
local before = #S.List(1)
for _, x in ipairs(S.List(1)) do ents[x.netId] = nil end
DB.vehicles.FILL1.citizenid = 'C9' -- an admin gave this one away meanwhile
S.Load()
check("listings come back after a restart", #S.List(1) == before - 1, #S.List(1) .. " vs " .. before)
check('a listing whose car the lot no longer holds is dropped', (function() for _, x in pairs(DB.listings) do if x.plate == 'FILL1' then return false end end return true end)())
local first = S.List(1)[1]
check('and their cars are back on display', first.netId and ents[first.netId] ~= nil)
ents[first.netId] = nil
check('a deleted car on display is put back', S.Respawn() == true and S.List(1)[1].netId and ents[S.List(1)[1].netId] ~= nil)

-- ── selling to the lot ──
owned('SB1', 'C1', 'blista', { balance = 100 })
local sb = car('SB1', 'blista', SELL, 1)
A.PlayerData.money.bank = 0
now = now + 5000
check('a financed car can\'t be sold to the lot (qb only checked that on the client)', not cb('vanta-vehiclesales:server:SellBack', 1) and DB.vehicles.SB1 ~= nil and A.PlayerData.money.bank == 0)
DB.vehicles.SB1.balance = 0
peds[1] = vector3(0, 0, 0)
now = now + 5000
check('not from across the map (qb had no distance check)', not cb('vanta-vehiclesales:server:SellBack', 1) and DB.vehicles.SB1 ~= nil)
peds[1] = SELL
now = now + 5000
check('selling to the lot pays half the shop price', cb('vanta-vehiclesales:server:SellBack', 1) == true and A.PlayerData.money.bank == 6500)
check('and the car is gone', DB.vehicles.SB1 == nil and not DoesEntityExist(sb))
check('the rate limit stops spamming', not cb('vanta-vehiclesales:server:SellBack', 1) and noted(1, 'error.slow_down'))

-- ── the client files at least compile ──
for _, file in ipairs({ 'client/main.lua' }) do
    local f = assert(io.open(file, 'rb'))
    local src = f:read('a'):gsub('`([^`\n]*)`', "joaat('%1')")
    f:close()
    local fn, err = load(src, '@' .. file)
    check(file .. ' compiles', fn ~= nil, err)
end

-- ── every text key exists ──
for _, file in ipairs({ 'server/main.lua', 'client/main.lua' }) do
    local f = assert(io.open(file, 'rb'))
    local src = f:read('a')
    f:close()
    for key in src:gmatch("Lang:t%('([%w_%.]+)'") do
        if key:sub(-1) ~= '.' then check('English has ' .. key, Lang:t(key) ~= key) end
    end
end
for _, key in ipairs({ 'not_in_veh', 'not_driver', 'not_your_vehicle', 'too_far', 'not_out', 'already_listed', 'too_many', 'bad_price', 'no_space_on_lot', 'finish_payments', 'own_listing', 'not_enough_money', 'not_for_sale', 'no_sell_back', 'failed', 'slow_down' }) do
    check('English has error.' .. key, Lang:t('error.' .. key) ~= 'error.' .. key)
end

realPrint(('%d passed, %d failed'):format(passes, failures))
os.exit(failures == 0 and 0 or 1)
