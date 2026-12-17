--!strict
-- ReplicatedStorage.Shared.Economy.EconomyRules
-- Spicy Dollars in integer cents (BUILD_PLAN §1.4, §3.14, D26; brief v2 §13a): wages per in-game hour
-- (the minimum is S$3.00, owner D31), prices, gig pay by quality (Gigs/GigRules), developer-product grants
-- (Economy/Products), the receipt idempotency key, and the MONEY TERM of the human queue score, which
-- Roles/Ladder reads (queueMoney). Wallet stays server-life until W4. Pure.
-- Pocket money and the timed pass (what Server/Economy/Credits hands Economy/Bank): pocketMoney() is the
-- one amount a player is given, once, until jobs pay (Tunables economy.pocketMoneyCents; 0 switches it
-- off); pass("paintball") is the one pass the arena and both lounges read (brief v2 §13: "20 spicy cents
-- buys five in-game days of access, which also unlocks five days in the lounges"; S$2.00 since owner D31), with
-- the paintball contract's own words; passLeftWords says how long a pass has left in in-game days AND real minutes (a
-- five-day pass is 85 real minutes at owner D49's 16.9-minute day: the pass is in game days, so it rolls with the day).
-- The pass has ONE price and ONE length: Tunables economy.paintballPassCents and economy.paintballPassDays.
-- pass("paintball") reads them every time, its `offer` is the sentence a door or a desk shows, and
-- price("paintball_pass") reads the same number: there is no second copy to fall out of step.
-- PRICES holds what the venues sell that is not a corner-store item (those are Items/ItemRules): the brief's
-- coffee and nachos (S$1.20 and 50c since owner D31), the lounges' drinks, the hilltop lunch (S$1.00), the alley's own
-- ball (S$2.50), shoe rental (0: an extra, free while the desk says FREE BOWLING TODAY) and the alley's souvenirs (30c
-- to S$1.00). A venue
-- sells by id through the wallet (Credits.buy(player, id)), which reads item(id): the price and the NAMES row
-- together; an id with no price or no name is turned away with "That is not for sale yet." and a warning in
-- the server's log that names the id.
-- payWhy(rule) turns a Roles/Ladder pay rule into the few plain words a player reads beside the money
-- ("work.completed" -> "work").
-- Interface: WAGES; PRICES; NAMES; wage(job, hours) -> cents; price(itemId) -> cents?; item(itemId) -> Item?
--            ({ id, cents, name }); gigPay(gig, quality) -> Payout;
--            grant(catalog, productId) -> cents?; receiptKey(receipt) -> string; queueMoney(cents) -> S$;
--            pocketMoney() -> cents; pass(name) -> Bank.PassSpec?; passLeftWords(days, daySeconds) -> string;
--            payWhy(rule) -> string; PAY_WHY; PASS (the one pass on sale)

local Tunables = require("../Config/Tunables")
local GigRules = require("../Gigs/GigRules")
local ItemRules = require("../Items/ItemRules")
local Bank = require("./Bank")
local Products = require("./Products")

local EconomyRules = {}

-- economy/wages.json defaults (cents per in-game hour)
-- (owner D31: jobs pay about S$5 an in-game hour; the minimum is S$3. An in-game hour is 1/24 of Tunables
-- clock.realSecondsPerDay: 42 real seconds at owner D49's 1014 s day, was 30 at 720; the pay is per in-game hour)
EconomyRules.WAGES = table.freeze({
	minimum = 300,
	jobs = table.freeze({
		cashier = 300,
		barber_cut = 500,
		restock = 400,
		hospital_shift = 600,
		police_shift = 600,
		-- D30: the bowling alley's and the Lookout's jobs (Shared/Work/TownJobs)
		shoe_desk = 500,
		lane_attendant = 500,
		lookout_attendant = 500,
	}),
})

-- economy/prices.json defaults (cents); items price from Items/ItemRules; the paintball pass from its tunable.
-- (owner D31: ten times the first list, with the pay raised: a coffee is S$1.20)
-- stylua: ignore
EconomyRules.PRICES = table.freeze({ coffee = 120, nachos = 50, hot_cocoa = 100, green_tea = 80, snow_cone = 60, jetski_rental = 500,
	paintball_garb_set = 1000, wind_tunnel_balls = 150,
	hilltop_lunch = 100, -- the Lookout's restaurant, served to the table
	balloon_ride = 100, -- the hot air balloon, one leg (owner D48: "1 Spicy Dollar")
	bowling_ball = 250, lane_shoes = 0, -- the alley: your own ball; shoe rental is a free extra
	alley_postcard = 30, alley_pin_toy = 50, alley_mug = 80, alley_shirt = 100 }) -- the alley's gift shop

-- Whole cents for `hours` in-game hours of `job`; never below the minimum wage, rounded down so a
-- partial cent is never paid (the job service carries the remainder).
function EconomyRules.wage(job: string, hours: number): number
	local rate = math.max(EconomyRules.WAGES.minimum, EconomyRules.WAGES.jobs[job] or EconomyRules.WAGES.minimum)
	return math.floor(rate * math.max(0, hours) + 1e-9)
end

-- What a player reads for each thing on sale, set into the wallet's words ("Paid S$1.00 for a hot cocoa."):
-- every row of PRICES and every corner-store item (Items/ItemRules: its ids are the shelf's). Not the pass:
-- it has a name of its own (pass().why) and is sold only by wallet.pass.buy, which also grants it. A spec
-- holds that nothing has a price without a name or a name without a price, so an id never reaches a screen.
-- stylua: ignore
EconomyRules.NAMES = table.freeze({
	coffee = "coffee", nachos = "nachos", hot_cocoa = "a hot cocoa", green_tea = "a green tea", snow_cone = "a snow cone",
	jetski_rental = "a jet ski ride", paintball_garb_set = "paintball gear", wind_tunnel_balls = "wind tunnel balls",
	hilltop_lunch = "a hilltop lunch", balloon_ride = "a balloon ride", bowling_ball = "a bowling ball of your own", lane_shoes = "lane shoes",
	alley_postcard = "a postcard", alley_pin_toy = "a toy bowling pin", alley_mug = "an alley mug", alley_shirt = "an alley shirt",
	-- the corner store (Items/ItemRules.CATALOG)
	water_gun = "a water gun", frisbee = "a frisbee", football = "a football", bubbles = "bubbles", chalk = "sidewalk chalk",
	flashlight = "a flashlight", umbrella = "an umbrella", peanuts = "peanuts", bird_seed = "bird seed",
	dog_treats = "dog treats", newspaper = "a newspaper", camera = "a disposable camera", duct_tape = "duct tape",
	whoopee_cushion = "a whoopee cushion", harmonica = "a harmonica", air_horn = "an air horn", soda = "a soda",
	ice_cream_bar = "an ice cream bar", lawn_chair = "a lawn chair", radio = "a radio", bike_horn = "a bike horn",
	kite = "a kite", kick_ball = "a kick ball",
})

export type Item = { id: string, cents: number, name: string }

-- One thing on sale, as the wallet sells it (Credits.buy): its price and its name together, or nil when either
-- is missing (an id that is not on sale, or a row half added).
function EconomyRules.item(itemId: string): Item?
	local cents = EconomyRules.price(itemId)
	local name = (EconomyRules.NAMES :: { [string]: string })[itemId]
	if cents == nil or name == nil then
		return nil
	end
	return { id = itemId, cents = cents, name = name }
end

function EconomyRules.price(itemId: string): number?
	if itemId == "paintball_pass" then
		local spec = EconomyRules.pass("paintball")
		return if spec then spec.cents else nil
	end
	local p = EconomyRules.PRICES[itemId]
	if p then
		return p
	end
	local item = ItemRules.def(itemId)
	return if item then item.price else nil
end

function EconomyRules.gigPay(gig: string, quality: number): GigRules.Payout
	return GigRules.payout(gig, quality)
end

function EconomyRules.grant(
	catalog: Products.Catalog,
	productId: number,
	receipt: { CurrencySpent: any?, CurrencyType: any? }?
): number?
	local tier = Products.lookup(catalog, productId)
	return if tier then Products.grantFor(tier, receipt or {}) else nil
end

-- One credit per purchase: the key is the PurchaseId Roblox repeats on redelivery (D26).
function EconomyRules.receiptKey(receipt: { PurchaseId: string, PlayerId: number? }): string
	assert(type(receipt.PurchaseId) == "string" and receipt.PurchaseId ~= "", "receiptKey: PurchaseId missing")
	return receipt.PurchaseId
end

-- The money term of the human queue score: Spicy Dollars held (brief v2 §13a "queue rank = money plus
-- reputation"). Ladder multiplies it by Ladder.params.w.money.
function EconomyRules.queueMoney(cents: number): number
	return math.max(0, cents) / 100
end

-- The pocket money a player is given, once (whole cents; anything else reads as none).
function EconomyRules.pocketMoney(): number
	local v = Tunables.get("economy.pocketMoneyCents")
	return if type(v) == "number" and v >= 0 and v ~= math.huge and math.floor(v) == v then v else 0
end

local COUNT = { "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten" }

-- The timed passes on sale, by name. One so far: PASS (the arena and both lounges).
EconomyRules.PASS = "paintball"

function EconomyRules.pass(name: string): Bank.PassSpec?
	if name ~= EconomyRules.PASS then
		return nil
	end
	local cents = Tunables.get("economy.paintballPassCents") :: number
	local days = Tunables.get("economy.paintballPassDays") :: number
	return {
		name = "paintball",
		cents = cents,
		days = days,
		why = "a paintball pass",
		-- (word for word the paintball contract's "bought" and "has_pass": Shared/Minigames/Paintball/Contract)
		bought = `Pass bought: {COUNT[days] or tostring(days)} days of paintball and both lounges.`,
		has = "You already have a pass.",
		renewed = `Pass renewed: {COUNT[days] or tostring(days)} more days of paintball and both lounges.`,
		offer = `A pass is {Bank.amount(cents)} for {COUNT[days] or tostring(days)} in-game days of paintball and both lounges.`,
	}
end

-- A Roles/Ladder pay rule as a player reads it beside the money ("+S$5.00  work"), never the rule's own id.
EconomyRules.PAY_WHY = table.freeze({
	["work.completed"] = "work",
	["gig.completed"] = "a gig",
	["doctor.delivered"] = "a patient brought in", -- D30: a doctor's ambulance run
})

function EconomyRules.payWhy(rule: string?): string
	return (if rule then (EconomyRules.PAY_WHY :: { [string]: string })[rule] else nil) or "pay"
end

-- "4.2 in-game days left (about 50 minutes)"; "No pass" with nothing left. `daySeconds`: real seconds a day.
function EconomyRules.passLeftWords(days: number, daySeconds: number): string
	if not (days > 0) then
		return "No pass"
	end
	local minutes = math.max(1, math.ceil(days * daySeconds / 60))
	local real = if minutes == 1 then "about a minute" else `about {minutes} minutes`
	if days >= 1 then
		return `{string.format("%.1f", days)} in-game days left ({real})`
	end
	local hours = math.max(1, math.ceil(days * 24))
	return `{hours} in-game {if hours == 1 then "hour" else "hours"} left ({real})`
end

return EconomyRules
