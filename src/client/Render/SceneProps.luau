--!strict
-- StarterPlayer.StarterPlayerScripts.Client.Render.SceneProps
-- The few small things the people of the bite scene and the hospital hold or set down (owner D55: "better diverse
-- animations ... for those characters"; Infection/SceneActs poses them, this draws what is in their hands):
--   phone      in the hand of the bystander on the phone for help (Act "phoneCall"; ActStyle's side)
--   clipboard  in the hands of a nurse or doctor writing notes (Act "chart" | "notes")
--   drip       a drip stand with its bag beside a patient in the bed once the nurse has hung it (attribute Drip)
--   compress   a folded cold cloth on the patient's brow (attribute Compress)
-- Client-made parts like Render/MedicalView's eyes: anchored, no collision, no queries, no shadows, kept on the hand,
-- the head or beside the body every frame, one set per body, only for bodies that have one (the attributes are
-- watched; nothing is looked at for anyone else). Nothing here touches the server.
-- Interface: PROPS (sizes and colours); want(act, drip, compress) -> { [prop]: true } (pure);
--   start(opts { bodies }) -> stop()
-- No side effects on require.

local Import = require("../Import")
local SceneActs = Import.shared("Infection/SceneActs") :: typeof(require("../../shared/Infection/SceneActs"))

export type PropSpec = { size: { number }, color: { number }, material: string }

local SceneProps = {}

SceneProps.PROPS = table.freeze({
	phone = { size = { 0.14, 0.55, 0.28 }, color = { 30, 32, 38 }, material = "SmoothPlastic" },
	clipboard = { size = { 0.9, 1.15, 0.06 }, color = { 150, 112, 70 }, material = "Wood" },
	paper = { size = { 0.78, 0.95, 0.02 }, color = { 245, 245, 240 }, material = "SmoothPlastic" },
	pole = { size = { 0.12, 5.4, 0.12 }, color = { 200, 205, 210 }, material = "Metal" },
	stand = { size = { 1.2, 0.12, 1.2 }, color = { 190, 195, 200 }, material = "Metal" },
	bag = { size = { 0.5, 0.75, 0.18 }, color = { 215, 235, 245 }, material = "Glass" },
	compress = { size = { 0.9, 0.12, 0.45 }, color = { 240, 246, 250 }, material = "Fabric" },
}) :: { [string]: PropSpec }

-- want(act, drip, compress): which props a body has now
function SceneProps.want(act: any, drip: any, compress: any): { [string]: boolean }
	local out: { [string]: boolean } = {}
	if act == "phoneCall" then
		out.phone = true
	elseif act == "chart" or act == "notes" then
		out.clipboard = true
		out.paper = true
	end
	if drip == true then
		out.pole = true
		out.stand = true
		out.bag = true
	end
	if compress == true then
		out.compress = true
	end
	return out
end

local function part(name: string): BasePart
	local spec = SceneProps.PROPS[name]
	local p = Instance.new("Part")
	p.Name = "Prop" .. name
	p.Size = Vector3.new(spec.size[1], spec.size[2], spec.size[3])
	p.Color = Color3.fromRGB(spec.color[1], spec.color[2], spec.color[3])
	p.Material = (Enum.Material :: any)[spec.material]
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	if name == "bag" then
		p.Transparency = 0.35
	end
	return p
end

type Entry = { body: Model, parts: { [string]: BasePart }, conns: { RBXScriptConnection } }

function SceneProps.start(opts: { bodies: Instance }): () -> ()
	local RunService = game:GetService("RunService")
	local holder = Instance.new("Folder")
	holder.Name = "SceneProps"
	holder.Parent = workspace
	local watched: { [Model]: { RBXScriptConnection } } = {}
	local active: { [Model]: Entry } = {}

	local function refresh(body: Model)
		local want = SceneProps.want(body:GetAttribute("Act"), body:GetAttribute("Drip"), body:GetAttribute("Compress"))
		local e = active[body]
		if next(want) == nil then
			if e then
				for _, p in e.parts do
					p:Destroy()
				end
				active[body] = nil
			end
			return
		end
		if e == nil then
			e = { body = body, parts = {}, conns = {} }
			active[body] = e
		end
		local entry = e :: Entry
		for name in want do
			if not entry.parts[name] then
				local p = part(name)
				p.Parent = holder
				entry.parts[name] = p
			end
		end
		for name, p in entry.parts do
			if not want[name] then
				p:Destroy()
				entry.parts[name] = nil
			end
		end
	end

	local function watch(child: Instance)
		if not child:IsA("Model") or watched[child :: Model] then
			return
		end
		local body = child :: Model
		local function changed()
			refresh(body)
		end
		watched[body] = {
			body:GetAttributeChangedSignal("Act"):Connect(changed),
			body:GetAttributeChangedSignal("Drip"):Connect(changed),
			body:GetAttributeChangedSignal("Compress"):Connect(changed),
		}
		refresh(body)
	end
	local function unwatch(child: Instance)
		local body = child :: Model
		local conns = watched[body]
		if conns then
			for _, c in conns do
				c:Disconnect()
			end
			watched[body] = nil
		end
		local e = active[body]
		if e then
			for _, p in e.parts do
				p:Destroy()
			end
			active[body] = nil
		end
	end

	local function place(e: Entry)
		local body = e.body
		local root = body.PrimaryPart
		if root == nil or body.Parent == nil then
			return
		end
		local style = SceneActs.parseStyle(body:GetAttribute("ActStyle"))
		local handName = if style.side == "left" then "LeftHand" else "RightHand"
		local hand = body:FindFirstChild(handName)
		local other = body:FindFirstChild(if handName == "RightHand" then "LeftHand" else "RightHand")
		local head = body:FindFirstChild("Head")
		local p = e.parts
		if p.phone and hand and hand:IsA("BasePart") then
			p.phone.CFrame = hand.CFrame * CFrame.new(0, -0.25, -0.1)
		end
		if p.clipboard and other and other:IsA("BasePart") then
			local cf = other.CFrame * CFrame.new(0.35, -0.2, -0.3) * CFrame.Angles(-1.0, 0, 0)
			p.clipboard.CFrame = cf
			if p.paper then
				p.paper.CFrame = cf * CFrame.new(0, -0.05, -0.045)
			end
		end
		if p.compress and head and head:IsA("BasePart") then
			p.compress.CFrame = head.CFrame * CFrame.new(0, 0.38, -0.3) * CFrame.Angles(-0.35, 0, 0)
		end
		if p.pole then
			-- beside the bed, on the patient's right, standing on the floor
			local cf = root.CFrame
			local side = cf.RightVector * 2.4 + cf.LookVector * -0.6
			local floor = root.Position.Y - 3.2
			local base = Vector3.new(root.Position.X + side.X, floor, root.Position.Z + side.Z)
			p.pole.CFrame = CFrame.new(base + Vector3.new(0, 2.7, 0))
			if p.stand then
				p.stand.CFrame = CFrame.new(base + Vector3.new(0, 0.06, 0))
			end
			if p.bag then
				p.bag.CFrame = CFrame.new(base + Vector3.new(0.3, 5.0, 0))
			end
		end
	end

	for _, c in opts.bodies:GetChildren() do
		watch(c)
	end
	local conns = {
		opts.bodies.ChildAdded:Connect(watch),
		opts.bodies.ChildRemoved:Connect(unwatch),
		RunService.RenderStepped:Connect(function()
			for _, e in active do
				place(e)
			end
		end),
	}
	return function()
		for _, c in conns do
			c:Disconnect()
		end
		for body in table.clone(watched) do
			unwatch(body)
		end
		holder:Destroy()
	end
end

return SceneProps
