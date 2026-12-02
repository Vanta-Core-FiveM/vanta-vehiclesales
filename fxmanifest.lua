fx_version 'cerulean'
game 'gta5'
lua54 'yes'
name 'vanta-vehiclesales'
author 'Vanta Core (based on qb-vehiclesales by Kakarot)'
description 'Player used car lots for Vanta Core: listings, prices, sales and payouts all checked by the server'
version '2.0.0'
repository 'https://github.com/Vanta-Core-FiveM/vanta-vehiclesales'

provide 'qb-vehiclesales'

shared_scripts {
    '@vanta-core/shared/locale.lua',
    'locales/en.lua',
    'config.lua',
}

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server/main.lua',
}
client_script 'client/main.lua'

ui_page 'html/index.html'

files {
    'html/index.html',
    'html/vanta.css',
    'html/sales.css',
    'html/app.js',
}

dependencies {
    'vanta-core',
    'oxmysql',
    'vanta-garages', -- owns player_vehicles
}
