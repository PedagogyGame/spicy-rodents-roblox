--!strict
-- tools/probe_d56c/plates: the baked town's parts the client's ground ray (Client/World/ClientWorld.groundAt) treats
-- differently from what is drawn: under Town.Lots / Town.Roads, every non-colliding part by GroundPlate.like (stood on
-- or not), grouped by name prefix, material, thickness and transparency. A drawn plate that is NOT ground-like and lies
-- over the terrain is a place the squirrel stands inside what is drawn.
-- Usage: lune run tools/probe_d56c/plates.luau <Town.rbxm>
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local GroundPlate = require("@shared/World/GroundPlate")

local file = process.args[1] or "build/Town.rbxm"
local model = roblox.deserializeModel(fs.readFile(file))[1]
local groups: { [string]: { n: number, like: number, minY: number, maxY: number, ex: string } } = {}
local function prefix(name: string): string
	return (string.match(name, "^[%a_]+") or name)
end
for _, folderName in GroundPlate.FOLDERS do
	local folder = model:FindFirstChild(folderName)
	if folder == nil then
		print("no folder", folderName)
		continue
	end
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") then
			local p = d :: any
			local like = GroundPlate.like(p.Name, p.Size.Y, p.Transparency)
			local key = string.format(
				"%s %s coll=%s tr=%.1f %s",
				folderName,
				prefix(p.Name),
				tostring(p.CanCollide),
				p.Transparency,
				p.Material.Name
			)
			local g = groups[key]
			if g == nil then
				g = { n = 0, like = 0, minY = math.huge, maxY = -math.huge, ex = p:GetFullName() }
				groups[key] = g
			end
			g.n += 1
			if like then
				g.like += 1
			end
			g.minY = math.min(g.minY, p.Size.Y)
			g.maxY = math.max(g.maxY, p.Size.Y)
		end
	end
end
local keys = {}
for k in groups do
	table.insert(keys, k)
end
table.sort(keys)
for _, k in keys do
	local g = groups[k]
	print(string.format("%-70s n=%4d like=%4d sizeY %.2f..%.2f  e.g. %s", k, g.n, g.like, g.minY, g.maxY, g.ex))
end
