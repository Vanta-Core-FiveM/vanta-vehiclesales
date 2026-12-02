-- vanta-vehiclesales: the cars on display at the used car lots. Created on start by vanta-core's ExecuteSqlFile.
-- The car itself stays in vanta-garages' player_vehicles (held by Config.LotOwner while it's listed); this
-- only keeps the listing.

CREATE TABLE IF NOT EXISTS `vehiclesales_listings` (
    `id` INT(11) NOT NULL AUTO_INCREMENT,
    `plate` VARCHAR(50) NOT NULL,
    `zone` VARCHAR(50) NOT NULL,
    `spot` INT(11) NOT NULL,
    `seller` VARCHAR(50) NOT NULL,           -- citizenid
    `seller_name` VARCHAR(100) DEFAULT NULL,
    `seller_phone` VARCHAR(20) DEFAULT NULL,
    `model` VARCHAR(50) NOT NULL,
    `price` INT(11) NOT NULL,
    `description` VARCHAR(300) DEFAULT NULL,
    `listed_at` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (`id`),
    UNIQUE KEY `plate_unique` (`plate`),
    UNIQUE KEY `zone_spot` (`zone`, `spot`),
    KEY `seller` (`seller`)
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
