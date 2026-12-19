--!strict
-- D56 line B: does the Animator apply the clips' Root bone key on the hero body as Server/Assets/HeroArt prepares it?
-- The clips (tools/blender/heroes) key the pose tree RootPart -> Root -> Hips ...; HeroArt renames the imported part
-- that holds the bones (RootPart) to SkinRoot and adds a new RootPart. rig_idle_probe found the Root bone never moves
-- (Hips stay at 0.75 st in every clip although Idle keys Root 0.095 st down and Run pitches it). This loads Idle and
-- Run three ways and reads Root's Transform after one StepAnimations at a few times:
--   asBuilt   the body as the game builds it (bones under "SkinRoot");
--   renamed   the bones' part named back to "RootPart" (the game's root renamed "GameRoot" for the test);
--   moved     a candidate fix: the bone tree moved under the game's RootPart (Root.CFrame = 0, -HipHeight, 0);
--   fresh     the asset as InsertService delivers it (no HeroArt.prepare at all).
--   node tools/cloud/cloud.mjs run_engine_tests tools/cloud/tasks/rig_root_probe.luau --version <v> --place ci

local RS = game:GetService("ReplicatedStorage")
local SSS = game:GetService("ServerScriptService")
local server = SSS:WaitForChild("Server")
local HeroArt = (require :: any)(server.Assets.HeroArt)
local BodyFactory = (require :: any)(server.Actors.BodyFactory)
local HeroAssets = (require :: any)(RS.Shared.Actors.HeroAssets)

local function r3(x: number): number
	return math.round(x * 1000) / 1000
end

local result: { [string]: any } = { suite = "rig_root_probe", placeVersion = game.PlaceVersion }
result.install = HeroArt.install()

local function measure(model: Model): { [string]: any }
	model.Parent = workspace
	local bones: { [string]: Bone } = {}
	for _, d in model:GetDescendants() do
		if d:IsA("Bone") then
			bones[d.Name] = d
		end
	end
	local host = model:FindFirstChildOfClass("AnimationController") or Instance.new("AnimationController")
	host.Parent = model
	local animator = host:FindFirstChildOfClass("Animator") or Instance.new("Animator")
	animator.Parent = host
	local out: { [string]: any } = {
		rootParent = bones.Root and bones.Root.Parent and bones.Root.Parent.Name,
		primary = model.PrimaryPart and model.PrimaryPart.Name,
	}
	for _, name in { "Idle", "Run", "Leap" } do
		local anim = Instance.new("Animation")
		anim.AnimationId = HeroAssets.CLIPS.squirrel[name].id
		local t = animator:LoadAnimation(anim)
		local waited = 0
		while t.Length <= 0 and waited < 10 do
			waited += task.wait(0.1)
		end
		local rows = {}
		for _, f in { 0, 0.25, 0.5 } do
			for _, b in bones do
				b.Transform = CFrame.identity
			end
			t:Play(0, 1, 0)
			t.TimePosition = f * t.Length;
			(animator :: any):StepAnimations(0)
			local root, hips = bones.Root, bones.Hips
			local p = root.Transform.Position
			local rx, ry, rz = root.Transform:ToOrientation()
			local hx = hips and select(1, hips.Transform:ToOrientation()) or 0
			table.insert(rows, {
				f = f,
				rootPos = { r3(p.X), r3(p.Y), r3(p.Z) },
				rootRot = { r3(rx), r3(ry), r3(rz) },
				hipsPitch = r3(hx),
				hipsY = r3(hips.TransformedWorldCFrame.Position.Y - (model.PrimaryPart :: BasePart).Position.Y),
			})
			t:Stop(0);
			(animator :: any):StepAnimations(0)
		end
		out[name] = rows
	end
	model:Destroy()
	return out
end

local built = BodyFactory.build("squirrel", "spicy", 951)
result.asBuilt = measure(built)

local renamed = BodyFactory.build("squirrel", "spicy", 952)
local gameRoot = renamed.PrimaryPart :: BasePart
gameRoot.Name = "GameRoot"
local skin = renamed:FindFirstChild("SkinRoot") :: BasePart
skin.Name = "RootPart"
result.renamed = measure(renamed)

-- a candidate fix that keeps the game's RootPart: the bone tree moved under it (same world placement)
local moved = BodyFactory.build("squirrel", "spicy", 953)
do
	local rp = moved.PrimaryPart :: BasePart
	local bone = moved:FindFirstChild("Root", true) :: Bone
	local hipM = moved:GetAttribute("HipHeight") :: number
	bone.Parent = rp
	bone.CFrame = CFrame.new(0, -hipM, 0)
end
result.moved = measure(moved)

local okFresh, fresh = pcall(function()
	local asset = game:GetService("InsertService"):LoadAsset(HeroAssets.SPECIES.rodent.assetId)
	local m = asset:FindFirstChildWhichIsA("Model") or asset
	return m
end)
if okFresh then
	result.fresh = measure(fresh)
else
	result.freshError = tostring(fresh)
end
result.ok = true
return result
