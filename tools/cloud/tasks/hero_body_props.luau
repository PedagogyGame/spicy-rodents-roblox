--!strict
-- D56: what the hero body (Server/Assets/HeroArt, Actors/BodyFactory) carries that a live client might draw
-- differently from a part-built puppet: the model's streaming and level-of-detail settings, each part's (Massless,
-- CanCollide, the MeshParts' RenderFidelity, DoubleSided, HasSkinnedMesh), the joints (Motor6D / Weld C0, C1 and
-- what they join), the skinned parts' places against the Root bone and the toes as uploaded (InsertService) and as the
-- game builds them, and the controller under it.
--   node tools/cloud/cloud.mjs run_engine_tests tools/cloud/tasks/hero_body_props.luau --version <v> --place ci

local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local server = SSS:WaitForChild("Server")
local HeroArt = (require :: any)(server.Assets.HeroArt)
local BodyFactory = (require :: any)(server.Actors.BodyFactory)
local HeroAssets = (require :: any)(RS.Shared.Actors.HeroAssets)

local function r3(x: number): number
	return math.round(x * 1000) / 1000
end
local function v3(v: Vector3): { number }
	return { r3(v.X), r3(v.Y), r3(v.Z) }
end
local function try(f: () -> any): any
	local ok, v = pcall(f)
	return if ok then tostring(v) else "unreadable"
end

local function describe(model: Model): { [string]: any }
	local out: { [string]: any } = {
		name = model.Name,
		primary = if model.PrimaryPart then model.PrimaryPart.Name else nil,
		streaming = try(function()
			return model.ModelStreamingMode
		end),
		lod = try(function()
			return (model :: any).LevelOfDetail
		end),
		parts = {},
		joints = {},
		controller = {},
	}
	local rootBone: Bone? = nil
	local toe = math.huge
	for _, d in model:GetDescendants() do
		if d:IsA("Bone") then
			if d.Name == "Root" then
				rootBone = d
			end
			if string.match(d.Name, "_Toe$") then
				toe = math.min(toe, d.WorldPosition.Y)
			end
		end
	end
	local base = if rootBone then rootBone.WorldPosition.Y else 0
	out.rootBoneParent = if rootBone and rootBone.Parent then rootBone.Parent.Name else nil
	out.toeOverRootBone = r3(toe - base)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local rec: { [string]: any } = {
				class = d.ClassName,
				size = v3(d.Size),
				overRootBone = r3(d.Position.Y - base),
				bottomOverRootBone = r3(d.Position.Y - d.Size.Y / 2 - base),
				massless = d.Massless,
				collide = d.CanCollide,
				anchored = d.Anchored,
				transparency = d.Transparency,
			}
			if d:IsA("MeshPart") then
				rec.renderFidelity = try(function()
					return (d :: any).RenderFidelity
				end)
				rec.skinned = try(function()
					return (d :: any).HasSkinnedMesh
				end)
				rec.doubleSided = try(function()
					return (d :: any).DoubleSided
				end)
			end
			out.parts[d.Name] = rec
		elseif d:IsA("JointInstance") then
			local j = d :: JointInstance
			table.insert(out.joints, {
				name = j.Name,
				class = j.ClassName,
				part0 = if j.Part0 then j.Part0.Name else nil,
				part1 = if j.Part1 then j.Part1.Name else nil,
				c0 = v3(j.C0.Position),
				c1 = v3(j.C1.Position),
				enabled = j.Enabled,
			})
		elseif d:IsA("AnimationController") or d:IsA("Humanoid") or d:IsA("Animator") then
			table.insert(out.controller, d.ClassName .. " " .. d:GetFullName())
		end
	end
	return out
end

local result: { [string]: any } = { suite = "hero_body_props", placeVersion = game.PlaceVersion }
print("hero_body_props: start")
local okFresh, fresh = pcall(function()
	local asset = game:GetService("InsertService"):LoadAsset(HeroAssets.SPECIES.rodent.assetId)
	return asset:FindFirstChildWhichIsA("Model") or asset
end)
print("hero_body_props: loaded")
result.uploaded = if okFresh then describe(fresh) else tostring(fresh)
print("hero_body_props: described upload")
result.install = HeroArt.install()
print("hero_body_props: installed")
local body = BodyFactory.build("squirrel", "spicy", 990)
body.Parent = workspace
body:PivotTo(CFrame.new(10, 5, 10))
result.built = describe(body)
result.ok = true
return result
