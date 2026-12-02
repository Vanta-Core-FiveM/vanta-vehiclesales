# vanta-vehiclesales

Player used car lots for [Vanta Core](https://github.com/Vanta-Core-FiveM/vanta-core). Forked from qb-vehiclesales.

- **Selling:** drive your car to the lot's sell point and press `E`. Set an asking price and a description and the
  car goes on display. When it sells you get your share (`Config.SellerShare`) in the bank, even if you're offline,
  and a text on vanta-phone.
- **Buying:** walk up to a car on display to see its contract (price, seller, description) and buy it. It's
  spawned next to the lot with keys, and is yours like any other car in vanta-garages.
- **Taking it back:** the seller can take their own car off the lot.
- **Selling to the lot:** or sell straight to the lot for half the shop price (`Config.SellBack`).

## Requirements

- [vanta-core](https://github.com/Vanta-Core-FiveM/vanta-core) and [oxmysql](https://github.com/overextended/oxmysql)
- [vanta-garages](https://github.com/Vanta-Core-FiveM/vanta-garages), which owns the `player_vehicles` table
- [vanta-vehiclekeys](https://github.com/Vanta-Core-FiveM/vanta-vehiclekeys) (keys), vanta-phone (optional, texts),
  vanta-target (optional; without it, `[E]` prompts)

## Installation

Put this folder in your `resources` directory and add, after `vanta-core` and `vanta-garages`:

```cfg
ensure vanta-vehiclesales
```

It also answers to the `qb-vehiclesales` name. The `vehiclesales_listings` table is created on start
(`schema.sql`). Settings are in `config.lua`.

Moving from qb-vehiclesales: qb removed a listed car from `player_vehicles` and kept it in `occasion_vehicles`.
Give any old listings back to their sellers before switching:

```sql
INSERT INTO player_vehicles (citizenid, vehicle, hash, mods, plate, state)
    SELECT seller, model, model, mods, plate, 1 FROM occasion_vehicles;
```

### For other resources

The car stays in `player_vehicles` the whole time. While it's on the lot, its `citizenid` is
`Config.LotOwner` (`vanta-vehiclesales`), so no garage, phone app or depot shows it to anyone.

## Security

The server checks everything; the client only sends a price and a description (when listing) or a listing id.

- **Listing:** you must be driving the car at the lot's sell point; the plate and model are read off the car on
  the server and must match your row in `player_vehicles` (so a fake plate doesn't work). Financed cars
  (`balance > 0`) can't be listed unless `Config.AllowFinanced`. The price must be a whole number within
  `Config.Price` (also at most 3x the shop price). Mods are never taken from the client.
- **Buying:** you must be next to the car. Money is taken first, then one UPDATE moves the row to you, and it
  only matches while the lot still holds the car and the listing still exists. If it doesn't match, you get your
  money back. A car is only ever sold once; the seller is paid once, online or offline.
- **Cars on display** are spawned, locked and frozen by the server with a lot plate (nobody's keys fit), and put
  back if they're deleted or moved. The seller's keys are removed when the car is listed.
- Rate limits on every action, and a lock per plate so two requests can't both get through.

### Changes from qb-vehiclesales

- **Any price:** the asking price was whatever the client sent, including negative numbers (which took money
  from the seller when sold offline) or text.
- **Free mods:** the car's mods came from the client when listing, and were written back to the database when it
  was bought or taken back, so anyone could give a car any upgrades by listing it and taking it back.
- **Selling a financed car:** selling to the lot only checked the finance on the client, so a car could be bought
  on finance and sold at once for half its price. It also had no distance check.
- **Seller data leak:** `qb-occasions:server:getSellerInformation` returned the whole `players` row (money,
  licence, metadata...) for any citizen id a client asked for.
- **Double buys:** buying checked the listing, took the money and inserted a new row with no lock and no check that
  it was still listed, so two buyers at once could both get the car.
- Cars on display were made by each client; buying spawned the car through a client callback and gave keys with
  the old client `SetOwner` event. Now the server spawns both and gives keys itself.
- Listing deleted the car's row and re-inserted it on sale, losing its garage, mileage and status. Now the same row
  just changes owner.
- Replaced: PolyZone, qb-menu and the Vue contract page with the Vanta UI; qb-phone mail with a vanta-phone text.
- Only English is included (the old translations used the old texts).

## Testing

```sh
lua tools/test_server.lua
```

Runs the server code against fake natives and a fake database (81 checks: prices, ownership, fake plates,
finance, the sell page, listing, display cars, contracts, buying (money first, the guarded update, refunds,
double buys), offline sellers, taking a car back, a full lot, restarts, selling to the lot, the client file
compiling and every text key).

## Credits

Based on qb-vehiclesales by Kakarot and the QBCore Framework team; their history is kept in this repository's git log.

## License

GPL-3.0, like qb-vehiclesales (see LICENSE).
