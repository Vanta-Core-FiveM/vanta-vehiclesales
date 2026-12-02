Config = Config or {}

-- vanta-target interactions (on by default; `setr UseTarget false` in server.cfg for [E] prompts)
Config.UseTarget = GetConvar('UseTarget', 'true') ~= 'false' and GetResourceState('vanta-target') ~= 'missing'

-- ── Prices and money ───────────────────────────────────────────────────────
Config.Price = {
    min = 500,                 -- lowest asking price
    max = 2500000,             -- highest asking price
    maxOfShopPrice = 3.0,      -- and at most this many times the vehicle's shop price (0 = no limit)
}
Config.SellerShare = 0.77      -- the seller gets this share of the price; the lot keeps the rest
Config.PayAccounts = { 'bank', 'cash' } -- the buyer pays from the first of these that has enough
Config.AllowFinanced = false   -- may a car that still has finance owing (balance > 0) be listed?
Config.SellBack = { enabled = true, share = 0.5 } -- sell straight to the lot for this share of the shop price
Config.MaxListingsPerPlayer = 3
Config.DescriptionLength = 300

-- ── Distances (checked on the server) ──────────────────────────────────────
Config.SellDistance = 6.0      -- from the sell point, while driving the car
Config.ViewDistance = 6.0      -- from a car on display, to see its contract or buy it

-- The seller gets a text (vanta-phone) when their car is sold
Config.TextSeller = true
Config.LotNumber = 'Used Car Lot'

-- While a car is on the lot, its player_vehicles row belongs to this (not a real citizen id), so no garage,
-- phone or depot shows it to anyone. It's given to the buyer, or back to the seller.
Config.LotOwner = 'vanta-vehiclesales'

Config.Zones = {
    ['SandyOccasions'] = {
        BusinessName = "Larry's Vehicle Sales",
        SellVehicle = vector4(1235.61, 2733.44, 37.4, 0.42),    -- drive here to sell
        BuyVehicle = vector4(1213.31, 2735.4, 38.27, 182.5),    -- bought (or taken back) cars appear here
        VehicleSpots = {
            vector4(1237.07, 2699, 38.27, 1.5),
            vector4(1232.98, 2698.92, 38.27, 2.5),
            vector4(1228.9, 2698.78, 38.27, 3.5),
            vector4(1224.9, 2698.51, 38.27, 2.5),
            vector4(1220.93, 2698.28, 38.27, 2.5),
            vector4(1216.97, 2698.05, 38.27, 0.5),
            vector4(1216.67, 2709.21, 38.27, 1.5),
            vector4(1220.67, 2709.26, 38.27, 1.5),
            vector4(1224.53, 2709.27, 38.27, 2.5),
            vector4(1228.52, 2709.42, 38.27, 1.5),
            vector4(1232.53, 2709.49, 38.27, 1.5),
            vector4(1236.71, 2709.51, 38.27, 1.6),
            vector4(1216.41, 2717.99, 38.27, 1.5),
            vector4(1220.39, 2718, 38.27, 0.5),
            vector4(1224.35, 2718.07, 38.27, 1.5),
            vector4(1228.41, 2718.22, 38.27, 1.5),
            vector4(1249.63, 2707.84, 38.27, 99.5),
            vector4(1248.92, 2712.25, 38.27, 101.5),
            vector4(1247.3, 2716.59, 38.27, 120.5),
            vector4(1244.09, 2720.4, 38.27, 149.5),
            vector4(1239.93, 2722.39, 38.27, 163.5),
            vector4(1248.28, 2727.41, 38.53, 338.5),
            vector4(1251.84, 2725.65, 38.52, 331.5),
            vector4(1255.19, 2723.21, 38.44, 309.5),
            vector4(1257.28, 2719.77, 38.49, 296.5),
        }
    }
}
