--!strict
-- Hero-on-lawn probe (owner D56): the uploaded Spicy Rodent (and squirrel) placed on boot terrain exactly as
-- Controllers/Squirrel draws the held body (root = feet point * CFrame.new(0, HipHeight, 0), the feet point on the
-- client's ground), then measured against the terrain-only ray under each part of it: the rest-pose toe and foot
-- bones (Bone.TransformedWorldCFrame), the skinned meshes' bounds, SkinRoot. A body whose rest toes or mesh bottom
-- sit under the ground is sunk by its asset, whatever the ground; one whose toes are on it is not.
--   node tools/cloud/cloud.mjs run_engine_tests tools/cloud/tasks/hero_lawn_probe.luau --version <v> --place ci
local SSS = game:GetService("ServerScriptService")
local RS = game:GetService("ReplicatedStorage")
local SP = game:GetService("StarterPlayer")
local server = SSS:FindFirstChild("Server") :: Instance
local worldGen = server:FindFirstChild("WorldGen") :: Instance
local client = (SP:FindFirstChild("StarterPlayerScripts") :: Instance):FindFirstChild("Client") :: Instance
local function req(parent: Instance, ...: string): any
	local at = parent
	for _, n in { ... } do
		at = at:FindFirstChild(n) or error(`missing {n} under {at:GetFullName()}`)
	end
	return (require :: any)(at)
end
local result: { [string]: any } = { suite = "hero_lawn_probe", placeVersion = game.PlaceVersion }
req(worldGen, "WorldTerrain").write(workspace.Terrain)
task.wait(1)
local HeroArt = req(server, "Assets", "HeroArt")
local BodyFactory = req(server, "Actors", "BodyFactory")
local Units = req(RS:FindFirstChild("Shared") :: Instance, "Config", "Units")
local ClientWorld = req(client, "World", "ClientWorld")
local world = ClientWorld.get()
result.install = HeroArt.install()

local terrainOnly = RaycastParams.new()
terrainOnly.FilterType = Enum.RaycastFilterType.Include
terrainOnly.FilterDescendantsInstances = { workspace.Terrain }
local function ground(x: number, z: number, from: number): number?
	local hit = workspace:Raycast(Vector3.new(x, from + 3, z), Vector3.new(0, -40, 0), terrainOnly)
	return if hit then hit.Position.Y else nil
end
local function r3(v: number?): number?
	return if v then math.floor(v * 1000 + 0.5) / 1000 else nil
end

-- open spots like the screenshots': a painted yard behind a house, a district lawn, a park lawn (ground_stand_probe)
local SPOTS: { { name: string, x: number, z: number } } = {
	{ name = "yard LeafyGrass", x = -94.214, z = -94.111 },
	{ name = "lawn quay_grass_west", x = 1775.487, z = 761.419 },
	{ name = "park north_sycamore_park", x = 139.982, z = 811.856 },
}
local bodies = {}
for _, case in { { "squirrel", "spicy", "rodent" }, { "squirrel", "normal", "squirrel" } } do
	for si, spot in SPOTS do
		local body = BodyFactory.build(case[1], case[2], 950 + #bodies)
		body.Parent = workspace
		local hip = body:GetAttribute("HipHeight") or 0
		local x, z = spot.x, spot.z
		local feetY = world.groundAt(x, z, (ground(x, z, 30) or 0) + 0.5)
		local yaw = si * 1.3
		local cf = Units.yawCFrame(yaw, Vector3.new(x, feetY, z)) * CFrame.new(0, hip, 0)
		body:PivotTo(cf)
		task.wait()
		local rec: { [string]: any } =
			{ body = case[3], spot = spot.name, hero = body:GetAttribute("Hero"), hip = hip, feetY = r3(feetY) }
		local root = body.PrimaryPart :: BasePart
		rec.rootOverFeet = r3(root.Position.Y - feetY)
		local skin = body:FindFirstChild("SkinRoot") :: BasePart?
		rec.skinRootMinusGround = if skin
			then r3(skin.Position.Y - (ground(skin.Position.X, skin.Position.Z, feetY) or 0))
			else nil
		local bones = {}
		local lowestBone, lowestName = math.huge, ""
		for _, d in body:GetDescendants() do
			if d:IsA("Bone") then
				local p = d.TransformedWorldCFrame.Position
				local g = ground(p.X, p.Z, feetY)
				if g and (string.find(d.Name, "Toe") or string.find(d.Name, "Foot")) then
					bones[d.Name] = r3(p.Y - g)
				end
				if g and p.Y - g < lowestBone then
					lowestBone, lowestName = p.Y - g, d.Name
				end
			end
		end
		rec.toeFootBonesOverGround = bones
		rec.lowestBone = { name = lowestName, overGround = r3(lowestBone) }
		local meshes = {}
		for _, d in body:GetDescendants() do
			if d:IsA("MeshPart") then
				local bottom = d.Position.Y - d.Size.Y / 2
				local g = ground(d.Position.X, d.Position.Z, feetY)
				meshes[d.Name] = {
					bottomOverGround = if g then r3(bottom - g) else nil,
					sizeY = r3(d.Size.Y),
					skinned = d.HasSkinnedMesh,
				}
			end
		end
		rec.meshes = meshes
		table.insert(bodies, rec)
		body:Destroy()
	end
end
result.bodies = bodies

-- The clips the client plays on the held body while it stands (AnimationDriver.heroClip: "Idle"; "Stalk", held where
-- its creep stopped, while the stalk key LeftControl / C / L2 is down). A headless server's Animator does not pose
-- Bones (measured: every bone stayed at rest), so each clip's KeyframeSequence (KeyframeSequenceProvider) is applied
-- to the real rig's bones by hand, keyframe by keyframe (Pose.CFrame as Bone.Transform, no blending), and the bones'
-- and the skin's heights over the ground read back.
do
	local Heroes = req(RS:FindFirstChild("Shared") :: Instance, "Actors", "HeroAssets")
	local clips = Heroes.CLIPS.squirrel
	local KSP = game:GetService("KeyframeSequenceProvider")
	local spot = SPOTS[1]
	local x, z = spot.x, spot.z
	local feetY = world.groundAt(x, z, (ground(x, z, 30) or 0) + 0.5)
	local WATCH = {
		"Root",
		"Hips",
		"Pelvis",
		"Spine2",
		"Chest",
		"Neck",
		"Head",
		"Jaw",
		"Tail1",
		"Tail4",
		"Tail8",
		"BackL_Upper",
		"BackL_Lower",
		"BackL_Toe",
		"FrontL_Upper",
		"FrontL_Lower",
		"FrontL_Toe",
	}
	local poses = {}
	for _, name in { "Idle", "Stalk", "Walk", "Run" } do
		local clip = clips[name]
		local rec: { [string]: any } = { clip = name, id = clip and clip.id }
		local ok, ks = pcall(function()
			return KSP:GetKeyframeSequenceAsync(clip.id)
		end)
		if not ok or ks == nil then
			rec.error = tostring(ks)
			table.insert(poses, rec)
			continue
		end
		local body = BodyFactory.build("squirrel", "spicy", 990)
		body.Parent = workspace
		local hip = body:GetAttribute("HipHeight") or 0
		body:PivotTo(Units.yawCFrame(0.7, Vector3.new(x, feetY, z)) * CFrame.new(0, hip, 0))
		local bones: { [string]: Bone } = {}
		for _, d in body:GetDescendants() do
			if d:IsA("Bone") then
				bones[d.Name] = d
			end
		end
		local frames = {}
		for _, k in (ks :: Instance):GetChildren() do
			if k:IsA("Keyframe") then
				table.insert(frames, k)
			end
		end
		table.sort(frames, function(a: Keyframe, b: Keyframe)
			return a.Time < b.Time
		end)
		rec.keyframes = #frames
		local samples = {}
		local step = math.max(1, math.floor(#frames / 6))
		for fi = 1, #frames, step do
			local kf = frames[fi]
			for _, b in bones do
				b.Transform = CFrame.identity
			end
			local matched = 0
			for _, pose in kf:GetDescendants() do
				if pose:IsA("Pose") and bones[pose.Name] then
					bones[pose.Name].Transform = pose.CFrame
					matched += 1
				end
			end
			local s: { [string]: any } = { t = r3(kf.Time), posesMatched = matched }
			local lowest, lowestName = math.huge, ""
			for bn, b in bones do
				local p = b.TransformedWorldCFrame.Position
				local g = ground(p.X, p.Z, feetY) or feetY
				if p.Y - g < lowest and bn ~= "Root" then
					lowest, lowestName = p.Y - g, bn
				end
				if table.find(WATCH, bn) then
					s[bn] = r3(p.Y - g)
				end
			end
			s.lowestBone = `{lowestName} {r3(lowest)}`
			table.insert(samples, s)
		end
		rec.samples = samples
		table.insert(poses, rec)
		body:Destroy()
	end
	result.clipPoses = poses
end
result.ok = true
return result
