--!strict
-- ServerScriptService.Server.Assets.BalloonArt
-- The hot air balloon ride's art at boot (owner D48; data/art/balloon.json -> Shared/Generated/BalloonArt; the art
-- lane's tools/blender/balloon). Until the art lane uploads a Model (an assetId) the bake's greybox stays as it is:
--   * balloon: the uploaded Model (its pivot the basket floor's centre, +Z the basket's front) becomes
--     Workspace.Expansion.Balloon.BalloonArtTemplate: a copy of the greybox's BalloonTemplate keeping its Origin,
--     its Spot1..4 (and their EyeSockets) and its Flame (and Glow), the art's parts in place of the rest. Client/
--     Rides/BalloonView draws it in preference to the greybox.
--   * trees: each WildTree_<name> with an uploaded Model gets the art's parts at its Foot (the bake's attribute: the
--     trunk's foot, local +Z toward the pad); the greybox trunk stays as the invisible collider, the rest goes.
--   * bird: the uploaded Model becomes BirdArtTemplate, its WingL and WingR given the greybox's Hinge attributes.
-- Every art part is anchored and collides, queries and touches nothing. A Model that does not load is warned about
-- and the greybox kept. The rider and pilot sockets come from Shared/Rides/Balloon.sockets() (the art's when it has
-- them), so the art's Model need not carry them.
-- Interface: start(root?, env?) -> { balloon: boolean, trees: number, bird: boolean } (what was replaced);
--   KEEP (the greybox balloon's parts the art keeps)
-- Engine only inside the functions; no side effects on require.

local Import = require("../Import")
local Data = Import.shared("Data") :: typeof(require("../../shared/Data"))

local BalloonArt = {}

BalloonArt.KEEP = table.freeze({ Origin = true, Flame = true, Spot1 = true, Spot2 = true, Spot3 = true, Spot4 = true })

export type Env = { load: ((assetId: number) -> Instance)? }

local function load(env: Env?, id: number): Instance?
	local ok, res = pcall(function(): Instance
		if env and env.load then
			return env.load(id)
		end
		return game:GetService("InsertService"):LoadAsset(id)
	end)
	if not ok then
		warn(`[BalloonArt] asset {id} did not load: {res}`)
		return nil
	end
	local inst = res :: Instance
	-- LoadAsset hands back a Model holding the uploaded one
	local inner = inst:FindFirstChildWhichIsA("Model")
	return if inner and #inst:GetChildren() == 1 then inner else inst
end

local function pivotOf(inst: Instance): CFrame
	if inst:IsA("Model") then
		return inst:GetPivot()
	end
	return CFrame.new()
end

-- The art's parts, each placed at `frame` * (its place relative to the art's pivot), into `into`.
local function place(asset: Instance, frame: CFrame, into: Instance): number
	local inv = pivotOf(asset):Inverse()
	local n = 0
	for _, d in asset:GetDescendants() do
		if d:IsA("BasePart") then
			local cf = frame * (inv * d.CFrame)
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.Parent = into
			d.CFrame = cf
			n += 1
		end
	end
	return n
end

function BalloonArt.start(root: Instance?, env: Env?): { balloon: boolean, trees: number, bird: boolean }
	local done = { balloon = false, trees = 0, bird = false }
	if root == nil then
		local exp = workspace:FindFirstChild("Expansion")
		root = exp and exp:FindFirstChild("Balloon")
	end
	if root == nil then
		return done
	end
	local folder = root :: Instance
	local art = Data.default():module("BalloonArt") :: any
	if type(art) ~= "table" or art.balloon == nil then
		return done
	end
	-- the balloon
	local grey = folder:FindFirstChild("BalloonTemplate")
	local bid = art.balloon.assetId
	if type(bid) == "number" and grey and grey:IsA("Model") then
		local asset = load(env, bid)
		if asset then
			local m = grey:Clone()
			m.Name = "BalloonArtTemplate"
			for _, d in m:GetChildren() do
				if d:IsA("BasePart") and not BalloonArt.KEEP[d.Name] then
					d:Destroy()
				end
			end
			if place(asset, CFrame.new(), m) > 0 then
				m.Parent = folder
				done.balloon = true
			else
				m:Destroy()
			end
		end
	end
	-- the wild trees
	for name, tree in art.trees or {} do
		local id = tree.assetId
		local model = folder:FindFirstChild(`WildTree_{name}`)
		local foot = model and model:GetAttribute("Foot")
		if type(id) == "number" and model and typeof(foot) == "CFrame" then
			local asset = load(env, id)
			if asset then
				local art3 = Instance.new("Model")
				art3.Name = "Art"
				if place(asset, foot :: CFrame, art3) > 0 then
					for _, d in model:GetChildren() do
						if d:IsA("BasePart") then
							if string.sub(d.Name, 1, 5) == "Trunk" then
								d.Transparency = 1 -- (kept as the collider)
							else
								d:Destroy()
							end
						end
					end
					art3.Parent = model
					model:SetAttribute("Greybox", false)
					done.trees += 1
				else
					art3:Destroy()
				end
			end
		end
	end
	-- the bird
	local greyBird = folder:FindFirstChild("BirdTemplate")
	local did = art.bird and art.bird.assetId
	if type(did) == "number" and greyBird and greyBird:IsA("Model") then
		local asset = load(env, did)
		if asset then
			local m = Instance.new("Model")
			m.Name = "BirdArtTemplate"
			if place(asset, CFrame.new(), m) > 0 then
				for _, wing in { "WingL", "WingR" } do
					local g = greyBird:FindFirstChild(wing)
					local a = m:FindFirstChild(wing, true)
					if g and a then
						a:SetAttribute("Hinge", g:GetAttribute("Hinge"))
					end
				end
				local body = m:FindFirstChild("Body", true)
				if body and body:IsA("BasePart") then
					m.PrimaryPart = body
				end
				m.Parent = folder
				done.bird = true
			else
				m:Destroy()
			end
		end
	end
	return done
end

return BalloonArt
