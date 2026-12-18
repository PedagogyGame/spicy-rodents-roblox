--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Render.MedicalView
-- What a bitten person looks like on this client (owner 2026-11-10: "sometimes the symptoms should
-- show up a bit later"; hospital_police_infection §6.7 red eyes). The server writes one attribute on
-- the body, Med (Server/Infection/InfectionService), and nothing at all while the infection
-- incubates; this module draws it:
--   symptomatic  two red glowing eyes on the head and a faint red glow on the whole body (the
--                visible tell: the eyes alone were two 0.2-stud balls, about 5 px across at 30 studs
--                and not there at all from behind); Animation/AnimationDriver adds the stagger
--   down         the red eyes stay off (v5.4 turns them off at the scene); the pose is drawn by
--                Animation/AnimationDriver, which reads the same attribute (sitting on the ground)
--   stretcher    the ambulance's stretcher under the patient (owner D46: "load the patient on a stretcher"): a
--                wheeled cot whose mattress is at the hospital cot's height, its back raised behind them, along
--                the way they face (their legs toward its foot); AnimationDriver sits them up on it as on a cot.
--                The crew wheels it to the ambulance and, at the hospital, from the bay to the bed
--   carried      nothing here: on their feet, walking to the ambulance on their own (the crew member was bitten at
--                the scene: nobody to wheel the stretcher); the usual walk animation
--   transit      the body is not drawn at all on this client (carried off in the ambulance; the
--                server also sinks it under the ground, so a missed hide shows nothing either)
--   treated      nothing here (AnimationDriver sits the patient up on the cot)
--   recovering   (owner D55) cured, sitting up in the bed before the walk out: as treated
-- The cure in a bed (owner D46: "cure moment"): the server writes CuredAt (its time) on the body, and for CURE.secs
-- from then a warm white glow fades off the whole body (a Highlight; never green, never red).
-- The eyes are client-made parts kept on the head every frame (no welds into a body another machine
-- may own); the glow is a client-made Highlight on the body (fill only, hidden behind walls); hiding
-- is LocalTransparencyModifier on the body's parts and decals, put back when the attribute changes,
-- and re-applied to parts that stream in while it is hidden. The stretcher is client-made too (STRETCHER: 13 anchored
-- parts, no collision, kept under the body every frame with the eyes; one set per patient on one, reused).
-- No service access at require time (Lune requires this module).
-- Interface: start(opts { bodies }) -> stop(); look(med) -> { hidden, eyes, pose, glow?, stretcher? } (pure);
--   EYE { size, x, y, z, color }; GLOW { color, fill }; STRETCHER (the parts: name, size, pos (x across, y up from
--   the floor, z toward the patient's feet), color, tilt?); CURE { color, fill, secs }; cureFill(age) -> number? (pure:
--   the glow's fill transparency `age` seconds after the cure, nil when it is over)

export type Look = { hidden: boolean, eyes: boolean, pose: string?, glow: boolean?, stretcher: boolean? }
export type StretcherPart = {
	name: string,
	size: { number },
	pos: { number },
	color: { number },
	tilt: number?, -- radians the part leans back (its top toward the head end)
}

local Import = require("../Import")
local HospitalLayout =
	Import.shared("Infection/HospitalLayout") :: typeof(require("../../shared/Infection/HospitalLayout"))

local MedicalView = {}

-- on an R15 head (1.2 studs): either side of the nose, on the face (-Z is forward)
MedicalView.EYE = table.freeze({ size = 0.28, x = 0.2, y = 0.12, z = -0.55, color = { 255, 36, 28 } })
-- the fever glow: a red fill over the whole body, this transparent (faint, but there from any side)
MedicalView.GLOW = table.freeze({ color = { 255, 40, 30 }, fill = 0.8 })

-- The ambulance stretcher (studs; y up from the floor, z along it toward the patient's feet, 0 under their hips): the
-- mattress top at the hospital cot's height (HospitalLayout.BED.top), so the patient sits on it as on a cot
-- (Animation/AnimationDriver medPose). Colours from the hospital's cots (Server/Hospital/HospitalProps): no cross.
local TOP = HospitalLayout.BED.top
local METAL, CLOTH, BLUE, DARK = { 201, 208, 204 }, { 230, 229, 219 }, { 98, 142, 157 }, { 58, 63, 70 }
local MID = 0.7 -- the stretcher's middle is this far toward the feet from the hips
local function stretcherParts(): { StretcherPart }
	local out: { StretcherPart } = {
		{ name = "Frame", size = { 2.3, 0.22, 6.2 }, pos = { 0, TOP - 0.42, MID }, color = METAL },
		{ name = "Mattress", size = { 2.1, 0.3, 6 }, pos = { 0, TOP - 0.15, MID }, color = CLOTH },
		-- the back raised behind the patient, leaning back 25 degrees
		{
			name = "Backrest",
			size = { 2, 2.3, 0.28 },
			pos = { 0, TOP + 0.95, -1.3 },
			color = BLUE,
			tilt = math.rad(25),
		},
	}
	for _, side in { -1, 1 } do
		table.insert(out, {
			name = "Rail",
			size = { 0.12, 0.12, 4.2 },
			pos = { side * 1.15, TOP + 0.25, MID + 0.6 },
			color = METAL,
		})
		for _, along in { -2.6, 2.6 } do
			table.insert(out, {
				name = "Leg",
				size = { 0.18, TOP - 0.6, 0.18 },
				pos = { side * 0.95, 0.3 + (TOP - 0.6) / 2, MID + along },
				color = METAL,
			})
			table.insert(
				out,
				{ name = "Caster", size = { 0.3, 0.3, 0.3 }, pos = { side * 0.95, 0.15, MID + along }, color = DARK }
			)
		end
	end
	return out
end
MedicalView.STRETCHER = table.freeze(stretcherParts())

-- the cure's glow: warm white, from CURE.fill transparency to none over CURE.secs
MedicalView.CURE = table.freeze({ color = { 255, 244, 214 }, fill = 0.3, secs = 1.8 })

function MedicalView.cureFill(age: number): number?
	local c = MedicalView.CURE
	if age < 0 or age >= c.secs then
		return nil
	end
	return c.fill + (1 - c.fill) * (age / c.secs)
end

-- look(med): what the attribute means on screen. Unknown values draw nothing.
function MedicalView.look(med: any): Look
	if med == "symptomatic" then
		return { hidden = false, eyes = true, pose = "stagger", glow = true }
	elseif med == "down" then
		return { hidden = false, eyes = false, pose = "down" }
	elseif med == "stretcher" then
		return { hidden = false, eyes = false, pose = "bed", stretcher = true }
	elseif med == "carried" then
		return { hidden = false, eyes = false, pose = "walk" }
	elseif med == "transit" then
		return { hidden = true, eyes = false, pose = nil }
	elseif med == "treated" or med == "recovering" then
		-- (D55: "recovering", cured and sitting up in the bed before the walk out)
		return { hidden = false, eyes = false, pose = "bed" }
	end
	return { hidden = false, eyes = false, pose = nil }
end

type Entry = {
	body: Model,
	conn: RBXScriptConnection,
	added: RBXScriptConnection?,
	hidden: boolean,
	eyes: { BasePart }?,
	glow: Highlight?,
	stretcher: { BasePart }?,
	footDrop: number,
	cureConn: RBXScriptConnection?,
	cure: Highlight?,
	cureAt: number,
}

function MedicalView.start(opts: { bodies: Instance }): () -> ()
	local RunService = game:GetService("RunService")
	local entries: { [Instance]: Entry } = {}
	local holder = Instance.new("Folder")
	holder.Name = "MedicalView"
	holder.Parent = workspace
	local spare: { BasePart } = {}
	local spareStretchers: { { BasePart } } = {}
	local offsets: { CFrame } = {}
	for _, s in MedicalView.STRETCHER do
		-- (the stretcher's frame: -Z is the way the patient faces, so the feet are at -z)
		table.insert(offsets, CFrame.new(s.pos[1], s.pos[2], -s.pos[3]) * CFrame.Angles(s.tilt or 0, 0, 0))
	end

	local function stretcher(): { BasePart }
		local set = table.remove(spareStretchers)
		if set then
			return set
		end
		local out: { BasePart } = {}
		for _, s in MedicalView.STRETCHER do
			local part = Instance.new("Part")
			part.Name = "Stretcher" .. s.name
			part.Size = Vector3.new(s.size[1], s.size[2], s.size[3])
			part.Color = Color3.fromRGB(s.color[1], s.color[2], s.color[3])
			part.Material = if s.name == "Mattress" or s.name == "Backrest"
				then Enum.Material.Fabric
				else Enum.Material.SmoothPlastic
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			table.insert(out, part)
		end
		return out
	end

	-- studs from the body's root down to its soles (Animation/AnimationDriver's footDrop: the puppet's HipHeight
	-- attribute, else the Humanoid's)
	local function footDropOf(body: Model): number
		local hip = body:GetAttribute("HipHeight")
		if type(hip) == "number" then
			return hip
		end
		local hum = body:FindFirstChildOfClass("Humanoid")
		local root = body.PrimaryPart
		if hum and root then
			return hum.HipHeight + root.Size.Y / 2
		end
		return 3
	end

	local function setHidden(inst: Instance, hidden: boolean)
		if inst:IsA("BasePart") or inst:IsA("Decal") then
			pcall(function()
				(inst :: any).LocalTransparencyModifier = if hidden then 1 else 0
			end)
		end
	end

	local function eye(): BasePart
		local p = table.remove(spare)
		if p then
			return p
		end
		local e = MedicalView.EYE
		local part = Instance.new("Part")
		part.Name = "RedEye"
		part.Shape = Enum.PartType.Ball
		part.Size = Vector3.new(e.size, e.size, e.size)
		part.Material = Enum.Material.Neon
		part.Color = Color3.fromRGB(e.color[1], e.color[2], e.color[3])
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Transparency = 1 -- shown once it has been put on a head
		return part
	end

	local function apply(entry: Entry)
		local look = MedicalView.look(entry.body:GetAttribute("Med"))
		if look.hidden ~= entry.hidden then
			entry.hidden = look.hidden
			for _, d in entry.body:GetDescendants() do
				setHidden(d, look.hidden)
			end
			if entry.added then
				entry.added:Disconnect()
				entry.added = nil
			end
			if look.hidden then
				entry.added = entry.body.DescendantAdded:Connect(function(d: Instance)
					setHidden(d, true)
				end)
			end
		end
		if look.eyes and entry.eyes == nil then
			local a, b = eye(), eye()
			a.Parent, b.Parent = holder, holder
			entry.eyes = { a, b }
		elseif not look.eyes and entry.eyes then
			for _, p in entry.eyes do
				p.Parent = nil
				table.insert(spare, p)
			end
			entry.eyes = nil
		end
		if look.stretcher and entry.stretcher == nil then
			local set = stretcher()
			for _, p in set do
				p.Parent = holder
			end
			entry.stretcher = set
		elseif not look.stretcher and entry.stretcher then
			for _, p in entry.stretcher do
				p.Parent = nil
			end
			table.insert(spareStretchers, entry.stretcher)
			entry.stretcher = nil
		end
		if look.glow and entry.glow == nil then
			local g = MedicalView.GLOW
			local glow = Instance.new("Highlight")
			glow.Name = "Fever"
			glow.FillColor = Color3.fromRGB(g.color[1], g.color[2], g.color[3])
			glow.FillTransparency = g.fill
			glow.OutlineTransparency = 1
			glow.DepthMode = Enum.HighlightDepthMode.Occluded
			glow.Enabled = false -- switched on with the eyes, once the head is known to be drawn
			glow.Adornee = entry.body
			glow.Parent = holder
			entry.glow = glow
		elseif not look.glow and entry.glow then
			entry.glow:Destroy()
			entry.glow = nil
		end
	end

	local function add(child: Instance)
		if not child:IsA("Model") or entries[child] then
			return
		end
		local body = child :: Model
		local entry: Entry = {
			body = body,
			conn = nil :: any,
			added = nil,
			hidden = false,
			eyes = nil,
			glow = nil,
			stretcher = nil,
			footDrop = footDropOf(body),
			cureConn = nil,
			cure = nil,
			cureAt = -math.huge,
		}
		entry.conn = body:GetAttributeChangedSignal("Med"):Connect(function()
			apply(entry)
		end)
		entry.cureConn = body:GetAttributeChangedSignal("CuredAt"):Connect(function()
			local at = body:GetAttribute("CuredAt")
			if type(at) ~= "number" or MedicalView.cureFill(workspace:GetServerTimeNow() - at) == nil then
				return
			end
			entry.cureAt = at
			if entry.cure == nil then
				local c = MedicalView.CURE
				local glow = Instance.new("Highlight")
				glow.Name = "Cured"
				glow.FillColor = Color3.fromRGB(c.color[1], c.color[2], c.color[3])
				glow.FillTransparency = c.fill
				glow.OutlineTransparency = 1
				glow.DepthMode = Enum.HighlightDepthMode.Occluded
				glow.Adornee = body
				glow.Parent = holder
				entry.cure = glow
			end
		end)
		entries[child] = entry
		apply(entry) -- a body that streams in already ill
	end

	local function remove(child: Instance)
		local entry = entries[child]
		if entry == nil then
			return
		end
		entries[child] = nil
		entry.conn:Disconnect()
		if entry.cureConn then
			entry.cureConn:Disconnect()
		end
		if entry.cure then
			entry.cure:Destroy()
			entry.cure = nil
		end
		if entry.stretcher then
			for _, p in entry.stretcher do
				p.Parent = nil
			end
			table.insert(spareStretchers, entry.stretcher)
			entry.stretcher = nil
		end
		if entry.added then
			entry.added:Disconnect()
		end
		if entry.eyes then
			for _, p in entry.eyes do
				p.Parent = nil
				table.insert(spare, p)
			end
		end
		if entry.glow then
			entry.glow:Destroy()
			entry.glow = nil
		end
	end

	local conns: { RBXScriptConnection } = {}
	table.insert(conns, opts.bodies.ChildAdded:Connect(add))
	table.insert(conns, opts.bodies.ChildRemoved:Connect(remove))
	for _, child in opts.bodies:GetChildren() do
		add(child)
	end
	-- the eyes ride the head: placed after the frame's animation, where the head is drawn
	table.insert(
		conns,
		RunService.RenderStepped:Connect(function()
			local e = MedicalView.EYE
			local now = workspace:GetServerTimeNow()
			for _, entry in entries do
				-- the stretcher under a patient on one: level, along the way the body faces, on the floor under it
				local set = entry.stretcher
				local root = if set then entry.body.PrimaryPart else nil
				if set and root then
					local look = root.CFrame.LookVector
					local flat = Vector3.new(look.X, 0, look.Z)
					if flat.Magnitude < 1e-3 then
						flat = Vector3.new(0, 0, -1)
					end
					local pos = root.Position
					local base = CFrame.lookAt(
						Vector3.new(pos.X, pos.Y - entry.footDrop, pos.Z),
						Vector3.new(pos.X, pos.Y - entry.footDrop, pos.Z) + flat
					)
					local cfs = table.create(#set)
					for i in set do
						cfs[i] = base * offsets[i]
					end
					workspace:BulkMoveTo(set, cfs, Enum.BulkMoveMode.FireCFrameChanged)
				end
				-- the cure's glow fading off
				local cure = entry.cure
				if cure then
					local fill = MedicalView.cureFill(now - entry.cureAt)
					if fill == nil then
						cure:Destroy()
						entry.cure = nil
					else
						cure.FillTransparency = fill
					end
				end
				local eyes = entry.eyes
				if eyes then
					local head = entry.body:FindFirstChild("Head")
					-- no eyes on a head that is not drawn: your own body in first person (the camera
					-- fades it with LocalTransparencyModifier; two red balls would hang in the view)
					-- or a hidden one; nor on a body with no head part (the cyclists' puppets)
					local drawn = head ~= nil and head:IsA("BasePart") and head.LocalTransparencyModifier < 0.5
					if drawn then
						local cf = (head :: BasePart).CFrame
						-- a rounded townsperson's head says where its painted eyes are (Assets/PeopleArt)
						local at = (head :: BasePart):GetAttribute("EyeOffset")
						local ex, ey, ez = e.x, e.y, e.z
						if typeof(at) == "Vector3" then
							ex, ey, ez = at.X, at.Y, at.Z
						end
						eyes[1].CFrame = cf * CFrame.new(-ex, ey, ez)
						eyes[2].CFrame = cf * CFrame.new(ex, ey, ez)
						eyes[1].Transparency, eyes[2].Transparency = 0, 0
					else
						eyes[1].Transparency, eyes[2].Transparency = 1, 1
					end
					-- (no glow either on a body that is not drawn: your own in first person)
					if entry.glow and entry.glow.Enabled ~= drawn then
						entry.glow.Enabled = drawn
					end
				end
			end
		end)
	)

	return function()
		for _, c in conns do
			c:Disconnect()
		end
		for child, entry in entries do
			if entry.hidden then
				for _, d in entry.body:GetDescendants() do
					setHidden(d, false)
				end
			end
			remove(child)
		end
		holder:Destroy()
	end
end

return MedicalView
