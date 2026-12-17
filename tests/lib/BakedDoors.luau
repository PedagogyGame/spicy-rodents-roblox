--!strict
-- The homes' front doors as the bake builds them (Server/AI/HomeDoors from WorldGen/DoorSill.exterior on the bake's
-- plans): what the server reads off Workspace.Town.Lots, for the specs' TownAI worlds. Made once per run (the plans
-- take a few seconds).
local Bake = require("@worldgen/Bake")
local DoorSill = require("@worldgen/DoorSill")
local HomeDoors = require("@server/AI/HomeDoors")

local cached: { [string]: HomeDoors.Door }? = nil

return function(data: any): { [string]: HomeDoors.Door }
	if cached then
		return cached
	end
	local out: { [string]: HomeDoors.Door } = {}
	for _, p in Bake.plans(Bake.data()) do
		if p.kind == "lot" then
			local lot = data:lot(p.id)
			if lot then
				local d = HomeDoors.fromExterior(p.id, { lot.x, lot.z }, DoorSill.exterior(p))
				if d then
					out[p.id] = d
				end
			end
		end
	end
	cached = out
	return out
end
