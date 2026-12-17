--!strict
-- tools/bake/burrows/Build: the gopher burrows (BRIEF_ADDENDUM D53) as Instances, built only from the compiled layout
-- (Shared/World/BurrowLayout over generated/Burrows) and the owner's uploaded pieces (data/art/burrow_modules.json).
-- tools/bake/burrows.luau writes the result to build/Burrows.rbxm (Workspace.Burrows in the project files); the specs
-- build it in memory with the same call.
--   Burrows (Folder)
--     <network> (Model, ModelStreamingMode Atomic; attributes Space, Title, Site, Gophers)
--       Lining (Folder)  the parts the body and the camera meet inside (BurrowLayout lining: floors, the arch's walls
--                        and panels, roofs, the rooms' octagons), earth coloured, opaque in the bake so the tunnel
--                        camera's rays stop on them (Client/Camera/CameraRig skips parts at Transparency 1);
--                        Client/World/BurrowArt hides them on its own screen (LocalTransparencyModifier) once the
--                        owner's art is drawn. They are the look where the art is not loaded.
--       Art (Folder)     one Model per piece, no parts: attributes ArtModule (data/art/burrow_modules.json key),
--                        ArtAsset (its Roblox Model id), ArtPivot (CFrame: the piece's floor centre, its yaw), Piece,
--                        Kind, ArtTris, ArtMeshes, ArtHalf, ArtCheck, ArtCheckAt (tools/bake/sewers/Pipe.moduleFacts:
--                        the mesh that shows a turned or mirrored import). Server/World/BurrowService.loadArt loads each module once into
--                        ReplicatedStorage.BurrowArt; the client pivots copies to the slots near the body.
--     GopherArt (Configuration)  ArtModule "Gopher", ArtAsset: the owner's gopher rig (data/art/burrow_modules.json)
--       Lights (Folder)  a warm glow in each room and inside each mouth (a non-colliding, invisible part with a
--                        PointLight, baked disabled: Client/World/BurrowAmbience lights the network the body is in)
-- The terrain is carved (and the humps laid) at boot by Server/World/BurrowService from the layout, not here.
-- Interface: build(roblox, layout, art?) -> (Folder, Report)

local Kit = require("../sewers/Kit")
local Pipe = require("../sewers/Pipe")

local Build = {}

export type Report = { parts: number, slots: number, lights: number, networks: { [string]: number } }

Build.EARTH = { 104, 74, 46 } -- the lining's colour (the owner's soil, a shade darker)
Build.GLOW = { 255, 196, 128 } -- the rooms' warm light

-- a layout cf {x, y, z, yaw, pitch?, roll?} as a CFrame
function Build.cframe(roblox: any, cf: { number }): any
	local CF = roblox.CFrame
	return CF.new(cf[1], cf[2], cf[3])
		* CF.Angles(0, cf[4], 0)
		* CF.Angles(-(cf[5] or 0), 0, 0)
		* CF.Angles(0, 0, cf[6] or 0)
end

function Build.build(roblox: any, layout: any, art: any?): (any, Report)
	local kit = Kit.new(roblox)
	local CF = roblox.CFrame
	local root = roblox.Instance.new("Folder")
	root.Name = "Burrows"
	local report: Report = { parts = 0, slots = 0, lights = 0, networks = {} }
	local modules = if art then art.modules else {}
	local liningOf: { [string]: any } = {}
	for _, l in layout.lining do
		liningOf[l.piece] = l
	end
	for _, net in layout.networks do
		local before = kit.count
		local model =
			kit:model(root, net.id, { Space = net.space, Title = net.name, Site = net.site, Gophers = net.gophers })
		model.ModelStreamingMode = roblox.Enum.ModelStreamingMode.Atomic
		local liningFolder = kit:folder(model, "Lining")
		local artFolder = kit:folder(model, "Art")
		local lights = kit:folder(model, "Lights")
		for _, p in layout.pieces do
			if p.net ~= net.id then
				continue
			end
			local l = liningOf[p.id]
			for i, part in if l then l.parts else {} do
				kit:at(
					liningFolder,
					string.format("%s_%s%02d", string.match(p.id, "%.(.*)$") or p.id, part.role, i),
					Build.cframe(roblox, part.cf),
					part.size,
					Build.EARTH,
					"Ground",
					{ shadow = false, attrs = { Piece = p.id } }
				)
			end
			local entry = modules[p.module]
			local pivot = CF.new(p.frame[1], p.frame[2], p.frame[3]) * CF.Angles(0, p.frame[4], 0)
			local facts = Pipe.moduleFacts(kit, entry)
			kit:model(artFolder, string.match(p.id, "%.(.*)$") or p.id, {
				ArtModule = p.module,
				ArtAsset = if entry and entry.assetId then tostring(entry.assetId) else "",
				ArtPivot = pivot,
				ArtTris = facts.tris,
				ArtMeshes = facts.meshes,
				ArtHalf = facts.half,
				ArtCheck = facts.check,
				ArtCheckAt = facts.checkAt,
				Piece = p.id,
				Kind = p.kind,
			})
			report.slots += 1
			-- a glow in a room (over its origin) and just inside a mouth
			local at: any? = nil
			local range, brightness = 0, 0
			if p.kind == "Headquarters" then
				at, range, brightness = pivot * CF.new(0, 3.6, 0), 16, 0.7
			elseif p.kind == "Entrance" then
				local m = entry and entry.mouth
				at = pivot * CF.new(0, 3.2, if m then m[3] + 2.5 else 0)
				range, brightness = 10, 0.35
			end
			if at then
				local glow = kit:at(
					lights,
					string.match(p.id, "%.(.*)$") or p.id,
					at,
					{ 0.4, 0.4, 0.4 },
					Build.GLOW,
					"SmoothPlastic",
					{ visual = true, transparency = 1, shadow = false, attrs = { Piece = p.id } }
				)
				kit:light(glow, "PointLight", {
					Color = kit:color(Build.GLOW),
					Range = range,
					Brightness = brightness,
					Shadows = false,
				})
				report.lights += 1
			end
		end
		report.networks[net.id] = kit.count - before
	end
	-- the gopher rig the server loads with the pieces (Server/World/BurrowService.loadArt; Client/World/GopherView)
	local gopher = if art then art.gopher else nil
	local g = roblox.Instance.new("Configuration")
	g.Name = "GopherArt"
	g:SetAttribute("ArtModule", "Gopher")
	g:SetAttribute("ArtAsset", if gopher and gopher.assetId then tostring(gopher.assetId) else "")
	g.Parent = root
	report.parts = kit.count
	return root, report
end

return Build
