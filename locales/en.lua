local Translations = {
    error = {
        not_your_vehicle = "This isn't your vehicle",
        not_driver = 'You have to be driving the vehicle',
        not_in_veh = "You aren't in a vehicle",
        too_far = "You're too far away",
        not_enough_money = "You don't have enough money",
        finish_payments = 'You have to pay off this vehicle before you can sell it',
        no_space_on_lot = "There's no space on the lot",
        too_many = 'You already have %{max} vehicles for sale',
        bad_price = 'The price must be between $%{min} and $%{max}',
        not_for_sale = "This vehicle isn't for sale",
        already_listed = 'This vehicle is already for sale',
        not_out = "This vehicle can't be sold right now",
        own_listing = "That's your own vehicle",
        no_sell_back = "The lot won't buy this vehicle",
        slow_down = 'Slow down',
        failed = 'That didn\'t work, try again',
    },
    menu = {
        view_contract = 'View contract',
        view_contract_int = '[E] View contract',
        interaction = '[E] Sell vehicle',
    },
    success = {
        sold_car_for_price = 'You sold your car to the lot for $%{value}',
        car_up_for_sale = 'Your car is up for sale for $%{value}',
        vehicle_bought = 'Vehicle bought',
        vehicle_sold = 'Your %{model} sold, you got $%{value}',
        vehicle_returned = 'Your vehicle is back',
    },
    info = {
        used_vehicle_lot = 'Used car lot',
    },
    mail = {
        message = 'Your %{model} sold on the lot. $%{value} has been paid into your bank.',
    },
}

Lang = Lang or Locale:new({
    phrases = Translations,
    warnOnMissing = true
})
