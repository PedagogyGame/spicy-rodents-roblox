--!strict
-- ServerScriptService.Server.AI.HomeDoors
-- The street doors of the town's homes, for the townsfolk who live in them (owner D49: "stay in their houses more"):
-- where each front door stands, which way it faces out, its sill and its width, from what the bake built (a door's
-- place on a fitted-out home depends on its rooms: WorldGen/Builders/Fitout, so it is read, never worked out again).
-- In the engine from the lots' models (Workspace.Town.Lots: the street door's leaf, isFront); in Lune from the
-- bake's plans (WorldGen/DoorSill.exterior gives the same leaves). AI/TownAI takes the result as opts.doors.
-- Interface: entry(cx, cz, x, z, ax, az, sill, width) -> Door (the normal (ax, az) turned to face away from the lot's
--   centre); fromModels(lots folder, centreOf) -> { [lot]: Door }; fromExterior(lot, centre, doors) -> Door? (DoorSill doors);
--   isFront(lot, doorId, roomB) -> boolean; spot(door, out) -> (x, z) (`out` studs in front of the doorway; negative: inside)
-- Pure but fromModels (engine Instances).

export type Door = {
	x: number, -- the doorway's centre (the leaf, closed)
	z: number,
	nx: number, -- the way out (unit, flat)
	nz: number,
	sill: number, -- world height of the threshold
	width: number,
}

local HomeDoors = {}

function HomeDoors.entry(
	cx: number,
	cz: number,
	x: number,
	z: number,
	ax: number,
	az: number,
	sill: number,
	width: number
): Door
	local l = math.sqrt(ax * ax + az * az)
	if l < 1e-6 then
		ax, az, l = 0, 1, 1
	end
	ax, az = ax / l, az / l
	if (x - cx) * ax + (z - cz) * az < 0 then
		ax, az = -ax, -az
	end
	return { x = x, z = z, nx = ax, nz = az, sill = sill, width = width }
end

-- isFront(lot, doorId, roomB): is this leaf the lot's street door? A plain building's ("<lot>:front",
-- WorldGen/Builders/Building.door) or a shell's ("front" onto "outside", WorldGen/Builders/Shell: the fitted-out homes).
function HomeDoors.isFront(lot: string, doorId: any, roomB: any): boolean
	return doorId == lot .. ":front" or (doorId == "front" and roomB == "outside")
end

function HomeDoors.spot(door: Door, out: number): (number, number)
	return door.x + door.nx * out, door.z + door.nz * out
end

-- The front door of a lot from WorldGen/DoorSill.exterior's doors (part: a PartSpec with cx, cz; nx, nz; sill; width).
function HomeDoors.fromExterior(lot: string, centre: { number }, doors: { any }): Door?
	for _, d in doors do
		local a = d.part.attrs
		if a and HomeDoors.isFront(lot, a.DoorId, a.RoomB) then
			return HomeDoors.entry(centre[1], centre[2], d.part.cx, d.part.cz, d.nx, d.nz, d.sill, d.width)
		end
	end
	return nil
end

-- Every lot model's front door (a lot model is named after its lot; `centreOf` names the lot's footprint centre, from
-- Shared/Data: a lot it does not know is left out).
function HomeDoors.fromModels(lots: Instance, centreOf: (lot: string) -> (number?, number?)): { [string]: Door }
	local out: { [string]: Door } = {}
	for _, m in lots:GetChildren() do
		local cx, cz = centreOf(m.Name)
		if not m:IsA("Model") or cx == nil or cz == nil then
			continue
		end
		for _, d in m:GetDescendants() do
			if d:IsA("BasePart") and HomeDoors.isFront(m.Name, d:GetAttribute("DoorId"), d:GetAttribute("RoomB")) then
				local cf = d.CFrame
				local look = cf.LookVector
				out[m.Name] = HomeDoors.entry(
					cx,
					cz,
					cf.Position.X,
					cf.Position.Z,
					look.X,
					look.Z,
					cf.Position.Y - d.Size.Y / 2,
					d.Size.X
				)
				break
			end
		end
	end
	return out
end

return HomeDoors
