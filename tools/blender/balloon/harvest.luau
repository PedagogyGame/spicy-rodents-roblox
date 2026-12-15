--!strict
-- D48 art harvest (tools/blender/balloon/publish.py): InsertService:LoadAsset on the uploaded balloon, wild tree and
-- bird Models and a dump of every MeshPart (mesh id, size, centre relative to the Model's pivot, orientation, and
-- the SurfaceAppearance's map ids) so data/art/balloon.json can name each piece's own assets. The tree harvest's
-- route (tools/cloud/tasks/tree_harvest.luau). MODELS is filled in by publish.py.

local MODELS: { { key: string, assetId: number } } = {} -- @@MODELS@@

local InsertService = game:GetService("InsertService")

local function r4(x: number): number
	return math.round(x * 10000) / 10000
end
local function vec(v: Vector3): { number }
	return { r4(v.X), r4(v.Y), r4(v.Z) }
end

local result: { [string]: any } = { suite = "balloon_harvest", models = {} }
local ok = true

for _, spec in MODELS do
	local entry: { [string]: any } = { key = spec.key, assetId = spec.assetId }
	local good, loaded = pcall(function()
		return InsertService:LoadAsset(spec.assetId)
	end)
	if not good then
		entry.error = tostring(loaded)
		ok = false
		table.insert(result.models, entry)
		continue
	end
	local model: Instance = loaded
	local kids = loaded:GetChildren()
	if #kids == 1 and kids[1]:IsA("Model") then
		model = kids[1]
	end
	entry.name = model.Name
	local pivot = if model:IsA("Model") then (model :: Model):GetPivot() else CFrame.new()
	entry.pivot = vec(pivot.Position)
	local parts = {}
	for _, d in model:GetDescendants() do
		if d:IsA("MeshPart") then
			local rel = pivot:ToObjectSpace(d.CFrame)
			local rx, ry, rz = rel:ToOrientation()
			local p: { [string]: any } = {
				name = d.Name,
				meshId = d.MeshId,
				textureId = d.TextureID,
				size = vec(d.Size),
				meshSize = vec(d.MeshSize),
				offset = vec(rel.Position),
				rot = { r4(math.deg(rx)), r4(math.deg(ry)), r4(math.deg(rz)) },
				color = { math.round(d.Color.R * 255), math.round(d.Color.G * 255), math.round(d.Color.B * 255) },
				material = d.Material.Name,
				doubleSided = d.DoubleSided,
				collisionFidelity = d.CollisionFidelity.Name,
			}
			local sa = d:FindFirstChildOfClass("SurfaceAppearance")
			if sa then
				local function uri(prop: string): string
					local read, v = pcall(function()
						return ((sa :: any)[prop] :: any).Uri
					end)
					return if read then tostring(v) else "ERR " .. tostring(v)
				end
				p.surface = {
					colorMap = uri("ColorMapContent"),
					normalMap = uri("NormalMapContent"),
					roughnessMap = uri("RoughnessMapContent"),
					metalnessMap = uri("MetalnessMapContent"),
					alphaMode = sa.AlphaMode.Name,
				}
			end
			table.insert(parts, p)
		end
	end
	table.sort(parts, function(a, b)
		return a.name < b.name
	end)
	entry.parts = parts
	table.insert(result.models, entry)
	loaded:Destroy()
end

result.ok = ok
return result
