--!strict
-- ServerScriptService.Server.Assets.BalloonArt
-- The hot air balloon ride's art at boot (owner D48; data/art/balloon.json -> Shared/Generated/BalloonArt; the art
-- lane's tools/blender/balloon). The bake (tools/bake/balloon) already holds the art's pieces as MeshParts (attribute
-- Piece = the piece's name; the colour map on TextureID; Box collision, since Lune writes no collision geometry; a
-- tree's trunk visual only beside an invisible TrunkCollider). Off the boot path, for the balloon, each wild tree and
-- the bird, the uploaded Model (InsertService:LoadAsset(model.assetId): its MeshParts carry the pieces' names, their
-- SurfaceAppearances and their real collision geometry) is swapped in piece by piece: the uploaded part takes the
-- baked one's place (CFrame, name, attributes, children such as the Flame's Glow, transparency, shadow) and the
-- piece's collision from the JSON: CanCollide (and CanQuery) where its collision is not "none" (the balloon envelope
-- Hull, its basket Default, its tanks Box; a tree's Trunk Default), off for the rest. The templates (the balloon and
-- the bird: clones' sources, under the ground) collide with nothing: Client/Rides/BalloonView makes its copies'
-- Collide parts solid while landed. Once a tree's Trunk is swapped in its TrunkCollider goes.
-- A leaf card (alpha: AlphaMode Transparency) is swapped only when its SurfaceAppearance reads back Transparency (a
-- script's write is not to be relied on: Server/Assets/TreeArt); otherwise the baked card stays (its TextureID map
-- keeps its alpha). A Model that does not load is warned about and the bake kept as it is. Once the balloon's
-- template has its pieces swapped it carries attribute ArtSwapped (the count): Client/Rides/BalloonView copies the new
-- parts into the balloons it drew before.
-- Interface: start(root?, env?) -> { balloon: number, trees: number, bird: number } (pieces swapped in each);
--   swap(model, asset, pieces, template) -> number (the pieces swapped)
-- Engine only inside the functions; no side effects on require.

local Import = require("../Import")
local Data = Import.shared("Data") :: typeof(require("../../shared/Data"))

local BalloonArt = {}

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
	return res :: Instance
end

-- the leaf card's SurfaceAppearance reads AlphaMode Transparency (written if need be)
local function alphaTaken(part: Instance): boolean
	local sa = part:FindFirstChildOfClass("SurfaceAppearance")
	if sa == nil then
		return false
	end
	pcall(function()
		if (sa :: any).AlphaMode ~= Enum.AlphaMode.Transparency then
			(sa :: any).AlphaMode = Enum.AlphaMode.Transparency
		end
	end)
	local ok, mode = pcall(function()
		return (sa :: any).AlphaMode
	end)
	return ok and mode == Enum.AlphaMode.Transparency
end

-- Swaps the uploaded Model's parts into `model` in place of the baked parts of the same piece. `pieces` is the
-- art's list (generated BalloonArt); `template`: everything stays non-colliding.
function BalloonArt.swap(model: Instance, asset: Instance, pieces: { any }, template: boolean): number
	local byName: { [string]: any } = {}
	for _, piece in pieces do
		byName[piece.name] = piece
	end
	local uploaded: { [string]: BasePart? } = {}
	for _, d in asset:GetDescendants() do
		if d:IsA("BasePart") and byName[d.Name] and uploaded[d.Name] == nil then
			uploaded[d.Name] = d
		end
	end
	local n = 0
	for _, baked in model:GetDescendants() do
		local name = baked:GetAttribute("Piece")
		if not baked:IsA("BasePart") or type(name) ~= "string" then
			continue
		end
		local piece = byName[name]
		local new = uploaded[name]
		if piece == nil or new == nil then
			continue
		end
		if piece.alpha and not alphaTaken(new) then
			continue -- (the baked card stays)
		end
		uploaded[name] = nil
		local old = baked :: BasePart
		for key, value in old:GetAttributes() do
			new:SetAttribute(key, value)
		end
		for _, child in old:GetChildren() do
			if not child:IsA("SurfaceAppearance") then
				child.Parent = new
			end
		end
		new.Name = old.Name
		new.Anchored = true
		new.Transparency = old.Transparency
		new.CastShadow = old.CastShadow
		if name == "flame" then
			new.Material = Enum.Material.Neon
			new.Color = old.Color
		end
		local solid = piece.collision ~= "none" and not template
		new.CanCollide = solid
		new.CanQuery = solid
		new.CanTouch = false
		new.CFrame = old.CFrame
		new.Parent = old.Parent
		if model:IsA("Model") and (model :: Model).PrimaryPart == old then
			(model :: Model).PrimaryPart = new
		end
		old:Destroy()
		n += 1
		if name == "Trunk" and solid then
			local collider = model:FindFirstChild("TrunkCollider")
			if collider then
				collider:Destroy()
			end
		end
	end
	return n
end

function BalloonArt.start(root: Instance?, env: Env?): { balloon: number, trees: number, bird: number }
	local done = { balloon = 0, trees = 0, bird = 0 }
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
	local function run(what: any, model: Instance?, template: boolean): number
		if type(what) ~= "table" or type(what.assetId) ~= "number" or model == nil then
			return 0
		end
		if type(what.pieces) ~= "table" or #what.pieces == 0 then
			return 0
		end
		local asset = load(env, what.assetId)
		if asset == nil then
			return 0
		end
		local n = BalloonArt.swap(model, asset, what.pieces, template)
		asset:Destroy()
		return n
	end
	local template = folder:FindFirstChild("BalloonTemplate")
	done.balloon = run(art.balloon, template, true)
	if template and done.balloon > 0 then
		-- (every client redraws its balloons' pieces from the template once this changes: Client/Rides/BalloonView)
		template:SetAttribute("ArtSwapped", done.balloon)
	end
	for name, tree in art.trees or {} do
		done.trees += run(tree, folder:FindFirstChild(`WildTree_{name}`), false)
	end
	done.bird = run(art.bird, folder:FindFirstChild("BirdTemplate"), true)
	return done
end

return BalloonArt
