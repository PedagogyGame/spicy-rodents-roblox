--!strict
-- tools/review/zfight_scan: the flicker scan (tools/review/ZFight) over the baked rbxm files, across models and bakes.
-- Usage (repo root, after the bakes):
--   lune run tools/review/zfight_scan.luau [--tol 0.06] [--min-area 0.25] [--box x0 z0 x1 z1]
--     [--eye x y z [--range R]] [--bottoms] [--files a.rbxm,b.rbxm] [--json build/review/zfight.json] [--list N]
-- --box keeps pairs whose overlap lies in that world rectangle; --eye keeps pairs that the eye at that point can
-- see flicker: within R studs (default 1200) and farther than the pair's 24-bit depth distance (`from`).
-- --bottoms also lists faces that look down (left out by default: undersides on the ground or on a body).
-- Default files: every build/*.rbxm a place build maps into Workspace (Town, Attractions, Expansion_*, Sewers).
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local ZFight = require("./ZFight")

local tol, minArea, list = 0.06, 0.25, 30
local bottoms = false
local box: { number }? = nil
local eye: { number }? = nil
local range = 1200
local files: { string }? = nil
local jsonOut = "build/review/zfight.json"
do
	local a = process.args
	local i = 1
	while i <= #a do
		local k = a[i]
		if k == "--tol" then
			tol = assert(tonumber(a[i + 1]))
			i += 1
		elseif k == "--min-area" then
			minArea = assert(tonumber(a[i + 1]))
			i += 1
		elseif k == "--bottoms" then
			bottoms = true
		elseif k == "--list" then
			list = assert(tonumber(a[i + 1]))
			i += 1
		elseif k == "--range" then
			range = assert(tonumber(a[i + 1]))
			i += 1
		elseif k == "--json" then
			jsonOut = a[i + 1]
			i += 1
		elseif k == "--files" then
			files = string.split(a[i + 1], ",")
			i += 1
		elseif k == "--box" then
			box = {
				assert(tonumber(a[i + 1])),
				assert(tonumber(a[i + 2])),
				assert(tonumber(a[i + 3])),
				assert(tonumber(a[i + 4])),
			}
			i += 4
		elseif k == "--eye" then
			eye = { assert(tonumber(a[i + 1])), assert(tonumber(a[i + 2])), assert(tonumber(a[i + 3])) }
			i += 3
		else
			error("unknown argument: " .. k)
		end
		i += 1
	end
end

if not files then
	local found = {}
	for _, name in fs.readDir("build") do
		if
			name == "Town.rbxm"
			or name == "Attractions.rbxm"
			or name == "Sewers.rbxm"
			or string.match(name, "^Expansion_.*%.rbxm$")
		then
			table.insert(found, "build/" .. name)
		end
	end
	table.sort(found)
	files = found
end

local parts: { any } = {}
local source: { [any]: string } = {}
for _, path in assert(files) do
	for _, root in roblox.deserializeModel(fs.readFile(path)) do
		for _, d in root:GetDescendants() do
			if d:IsA("BasePart") then
				table.insert(parts, d)
				source[d] = path
			end
		end
	end
end

local t0 = os.clock()
local pairs_, stats = ZFight.scan(parts, { tol = tol, minArea = minArea, bottoms = bottoms })
local kept = {}
for _, p in pairs_ do
	local ok = true
	if box then
		ok = p.at[1] >= box[1] and p.at[1] <= box[3] and p.at[3] >= box[2] and p.at[3] <= box[4]
	end
	if ok and eye then
		local dx, dy, dz = p.at[1] - eye[1], p.at[2] - eye[2], p.at[3] - eye[3]
		local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
		-- the face must look toward the eye and be farther than its depth distance
		local toward = -(dx * p.n[1] + dy * p.n[2] + dz * p.n[3]) > 0
		ok = dist <= range and dist >= p.from and toward
	end
	if ok then
		table.insert(kept, p)
	end
end

local rows = {}
for _, p in kept do
	table.insert(rows, {
		a = p.a:GetFullName(),
		b = p.b:GetFullName(),
		fileA = source[p.a],
		fileB = source[p.b],
		sep = math.floor(p.sep * 1e4 + 0.5) / 1e4,
		from = math.floor(p.from + 0.5),
		area = math.floor(p.area * 100 + 0.5) / 100,
		at = { math.floor(p.at[1] * 10) / 10, math.floor(p.at[2] * 10) / 10, math.floor(p.at[3] * 10) / 10 },
		n = { math.round(p.n[1] * 100) / 100, math.round(p.n[2] * 100) / 100, math.round(p.n[3] * 100) / 100 },
		looks = p.looks,
	})
end
local dir = string.match(jsonOut, "^(.*)/[^/]+$")
if dir and not fs.isDir(dir) then
	fs.writeDir(dir)
end
fs.writeFile(
	jsonOut,
	serde.encode("json", { tol = tol, minArea = minArea, box = box, eye = eye, stats = stats, pairs = rows }, true)
)
print(
	string.format(
		"zfight: %d parts, %d faces in %.1f s; %d pairs within %.3f st (%d same look, %d covered); %d kept -> %s",
		#parts,
		stats.faces,
		os.clock() - t0,
		#pairs_ + stats.sameLook + stats.hidden,
		tol,
		stats.sameLook,
		stats.hidden,
		#kept,
		jsonOut
	)
)
for i = 1, math.min(list, #rows) do
	local r = rows[i]
	print(
		string.format(
			"  sep %.3f from %4d st  %6.2f st2 at (%.0f, %.1f, %.0f) n(%g,%g,%g)  %s  <>  %s",
			r.sep,
			r.from,
			r.area,
			r.at[1],
			r.at[2],
			r.at[3],
			r.n[1],
			r.n[2],
			r.n[3],
			r.a,
			r.b
		)
	)
end
