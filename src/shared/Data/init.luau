--!strict
-- ReplicatedStorage.Shared.Data
-- Read-only accessors over the compiled data (tools/compile output: generated/ on disk,
-- ReplicatedStorage.Shared.Generated in the engine). BUILD_PLAN §1.4, §3. Chunks load lazily on first
-- use through `Generated.Index`; a module the compiler has not produced yet reads as empty and is listed
-- by missing(), so callers never branch on the wave. Returned tables are the compiled ones: treat them
-- as read-only (they are frozen in the engine by table.freeze on load).
-- Pure apart from the loader: Data.new(loader) takes any `name -> module?`; Data.default() picks the
-- engine folder or the Lune path. No side effects on require.
-- Interface: new(loader) -> Data; default() -> Data; Data:index(); lots(); lot(id); lotType(t); routes()
--            (Routes/Registry); lanes(); roads(); cast(); forks(); woods() (the D34/D35 woods and climbs:
--            { routes, forks, trees }); wildlife(); nav(); colliders(); forage();
--            hollows(); quests(); markers(); assets(); population(); buildings(); bakeHash(); has(name);
--            missing(); module(name) for any other compiled module

local Registry = require("./Routes/Registry")
local TreeShapes = require("./World/TreeShapes")
local TreeFixes = require("./World/TreeFixes")

export type Loader = (name: string) -> any?

export type Data = {
	_load: Loader,
	_cache: { [string]: any },
	_missing: { [string]: boolean },
	_byId: { [string]: { [string]: any } },
	_routes: Registry.Registry?,
	index: (self: Data) -> any,
	module: (self: Data, name: string) -> { any },
	byId: (self: Data, name: string, id: string) -> any?,
	lots: (self: Data) -> { any },
	lot: (self: Data, id: string) -> any?,
	lotType: (self: Data, t: string) -> any?,
	routes: (self: Data) -> Registry.Registry,
	lanes: (self: Data) -> { any },
	roads: (self: Data) -> { any },
	cast: (self: Data) -> { any },
	forks: (self: Data) -> { any },
	woods: (self: Data, yield: Registry.Yield?) -> { routes: { any }, forks: { any }, trees: { any } },
	wildlife: (self: Data) -> any,
	nav: (self: Data) -> any,
	colliders: (self: Data) -> { any },
	forage: (self: Data) -> any,
	hollows: (self: Data) -> { any },
	quests: (self: Data) -> { any },
	markers: (self: Data) -> { any },
	assets: (self: Data) -> any,
	population: (self: Data) -> any,
	buildings: (self: Data) -> any,
	bakeHash: (self: Data) -> string?,
	has: (self: Data, name: string) -> boolean,
	missing: (self: Data) -> { string },
}

local Data = {}

local EMPTY = table.freeze({})

function Data.new(loader: Loader): Data
	local data = { _load = loader, _cache = {}, _missing = {}, _byId = {} } :: Data

	local function loadName(self: Data, name: string): any?
		local cached = self._cache[name]
		if cached ~= nil then
			return cached
		end
		local ok, mod = pcall(self._load, name)
		if not ok or mod == nil then
			return nil
		end
		self._cache[name] = mod
		return mod
	end

	function data.index(self: Data): any
		return loadName(self, "Index") or { modules = {} }
	end

	-- A compiled module by its Index name, its chunks concatenated in order (arrays) or the single
	-- chunk as is (records). Missing modules read as an empty table and are remembered.
	function data.module(self: Data, name: string): { any }
		local key = "module:" .. name
		local cached = self._cache[key]
		if cached ~= nil then
			return cached
		end
		local entry = self:index().modules[name]
		if not entry then
			self._missing[name] = true
			self._cache[key] = EMPTY
			return EMPTY :: any
		end
		local result: any
		if #entry.chunks == 1 then
			result = loadName(self, entry.chunks[1])
		else
			local all = {}
			for _, chunk in entry.chunks do
				for _, rec in (loadName(self, chunk) or {}) :: { any } do
					table.insert(all, rec)
				end
			end
			result = all
		end
		if result == nil then
			self._missing[name] = true
			result = EMPTY
		end
		self._cache[key] = result
		return result
	end

	function data.byId(self: Data, name: string, id: string): any?
		local map: { [string]: any }? = self._byId[name]
		if not map then
			local built: { [string]: any } = {}
			local list: { any } = self:module(name)
			for _, rec in list do
				if type(rec) == "table" and rec.id ~= nil then
					built[rec.id] = rec
				end
			end
			self._byId[name] = built
			return built[id]
		end
		return map[id]
	end

	function data.lots(self: Data)
		return self:module("Lots")
	end
	function data.lot(self: Data, id: string)
		return self:byId("Lots", id)
	end
	function data.lotType(self: Data, t: string)
		-- compiled as a map keyed by type name (data/authored/lot_types.json); arrays by id also work
		local m = self:module("LotTypes") :: any
		return m[t] or self:byId("LotTypes", t)
	end
	function data.routes(self: Data): Registry.Registry
		if not self._routes then
			local entry = self:index().modules.Routes
			local loaders = {}
			if entry then
				-- (the D56 tree fixes, data/tree_fit.json, Shared/World/TreeFixes: a few harvested boughs raised to where
				-- they come out of the bark or dropped, the hollow trees' drawn bark; the chunks themselves are as harvested)
				local fixes = if self:index().modules.TreeFixes then loadName(self, "TreeFixes") else nil
				for i, chunk in entry.chunks do
					loaders[i] = function()
						return TreeFixes.patchRecords(loadName(self, chunk) or {}, fixes)
					end
				end
			else
				self._missing.Routes = true
			end
			-- attraction routes (data/attractions.json: the bowling alley's ball-return vents and tunnels),
			-- world-space records after the harvest's chunks
			if self:index().modules.Attractions then
				table.insert(loaders, function()
					local a = loadName(self, "Attractions")
					return if a and a.routes then a.routes else {}
				end)
			end
			-- the storm drains (data/sewers.json, Shared/World/SewerLayout): enclosed runs 9301-9321, after the attractions
			if self:index().modules.Sewers then
				table.insert(loaders, function()
					local s = loadName(self, "Sewers")
					return if s and s.routes then s.routes else {}
				end)
			end
			-- the hollow trees and the fallen log (data/hollows.json, Shared/World/HollowLayout): enclosed runs 9411-9531
			if self:index().modules.HollowTrees then
				table.insert(loaders, function()
					local h = loadName(self, "HollowTrees")
					return if h and h.routes then h.routes else {}
				end)
			end
			-- the D32 tree shapes (data/tree_shapes.json, Shared/World/TreeShapes): grown boughs and planted trees, 9801-
			if self:index().modules.TreeShapes then
				table.insert(loaders, function()
					local s = loadName(self, "TreeShapes")
					return if s and s.routes then s.routes else {}
				end)
				-- and the D34/D35 woods and climbs (every other tree climbable), expanded from their compact form, 10001-
				-- (the longest chunk to load: the client's background build hands its yield on, Movement/RailWorld)
				table.insert(loaders, function(yield: Registry.Yield?)
					return (data.woods(self, yield)).routes
				end)
			end
			-- the D35 lamp-post climbs (data/lamp_posts.json, Shared/World/LampPosts): a climb per post, an arm where it has one
			if self:index().modules.LampPosts then
				table.insert(loaders, function()
					local l = loadName(self, "LampPosts")
					return if l and l.routes then l.routes else {}
				end)
			end
			-- the D53 gopher burrows (data/burrows.json, Shared/World/BurrowLayout): enclosed runs 9601-9699
			if self:index().modules.Burrows then
				table.insert(loaders, function()
					local b = loadName(self, "Burrows")
					return if b and b.routes then b.routes else {}
				end)
			end
			-- the D34 branch nooks, hangouts and spurs (Shared/World/BranchNooks, planned over every route above): 30001-
			local nookRoutes = self:index().modules.BranchNookRoutes
			if nookRoutes then
				for _, chunk in nookRoutes.chunks do
					table.insert(loaders, function()
						return loadName(self, chunk) or {}
					end)
				end
			end
			self._routes = Registry.new({ loaders = loaders, studsPerUnit = self:index().studsPerUnit })
		end
		return self._routes :: Registry.Registry
	end
	function data.lanes(self: Data)
		return self:module("Lanes")
	end
	function data.roads(self: Data)
		return self:module("Roads")
	end
	function data.cast(self: Data)
		return self:module("Cast")
	end
	-- the canopy forks: the harvest's, with the D32 tree shapes' grown and planted ones merged in (TreeShapes.mergeForks)
	function data.forks(self: Data)
		local cached = self._cache["forks:merged"]
		if cached ~= nil then
			return cached
		end
		local merged: { any } = self:module("Forks")
		-- (the D56 tree fixes: a dropped bough's fork gone, a raised one's where it now leaves the trunk)
		if self:index().modules.TreeFixes then
			merged = TreeFixes.patchForks(merged, loadName(self, "TreeFixes"))
		end
		if self:index().modules.TreeShapes then
			local s = loadName(self, "TreeShapes")
			if s and s.forks and #s.forks > 0 then
				merged = TreeShapes.mergeForks(merged :: any, s.forks) :: any
			end
			local w = data.woods(self)
			if #w.forks > 0 then
				merged = TreeShapes.mergeForks(merged :: any, w.forks) :: any
			end
		end
		-- and each lamp post's arm, a fork on its climb (Shared/World/LampPosts)
		if self:index().modules.LampPosts then
			local l = loadName(self, "LampPosts")
			if l and l.forks and #l.forks > 0 then
				merged = TreeShapes.mergeForks(merged :: any, l.forks) :: any
			end
		end
		self._cache["forks:merged"] = merged
		return merged
	end
	-- the D34/D35 woods and climbs (generated/TreeShapes `woods`, Shared/World/TreeShapes.expandWoods), expanded once:
	-- { routes, forks, trees } (empty when the compiled data has none); `yield` (Routes/Registry.Yield) is called between
	-- trees while it expands
	function data.woods(self: Data, yield: Registry.Yield?): { routes: { any }, forks: { any }, trees: { any } }
		local cached = self._cache["woods:expanded"]
		if cached ~= nil then
			return cached
		end
		local out = { routes = {}, forks = {}, trees = {} }
		local s = if self:index().modules.TreeShapes then loadName(self, "TreeShapes") else nil
		if s and s.woods then
			local routes, forks, trees = TreeShapes.expandWoods(s.woods, yield)
			out = { routes = routes, forks = forks :: { any }, trees = trees :: { any } }
		end
		self._cache["woods:expanded"] = out
		return out
	end
	function data.wildlife(self: Data)
		return self:module("Wildlife")
	end
	function data.nav(self: Data)
		return self:module("Nav")
	end
	function data.colliders(self: Data)
		return self:module("Colliders")
	end
	function data.forage(self: Data)
		return self:module("Forage")
	end
	function data.hollows(self: Data)
		return self:module("Hollows")
	end
	function data.quests(self: Data)
		return self:module("Quests")
	end
	function data.markers(self: Data)
		return self:module("Markers")
	end
	function data.assets(self: Data)
		return self:module("Assets")
	end
	function data.population(self: Data)
		return self:module("Population")
	end
	function data.buildings(self: Data)
		return self:module("Buildings")
	end
	function data.bakeHash(self: Data): string?
		local idx = self:index()
		return idx.bakeHash or (idx.harvestPin and idx.harvestPin.sha256)
	end
	function data.has(self: Data, name: string): boolean
		return self:index().modules[name] ~= nil
	end
	function data.missing(self: Data): { string }
		local out = {}
		for name in self._missing do
			table.insert(out, name)
		end
		table.sort(out)
		return out
	end

	return data
end

local defaultData: Data? = nil

-- The process-wide instance over the compiled data: Shared.Generated in the engine, generated/ in Lune.
function Data.default(): Data
	if defaultData then
		return defaultData
	end
	local loader: Loader
	if script ~= nil then
		local folder = (script :: any).Parent:FindFirstChild("Generated")
		loader = function(name: string): any?
			local m = folder and folder:FindFirstChild(name)
			if not m then
				return nil
			end
			local mod = (require :: any)(m)
			if type(mod) == "table" and not table.isfrozen(mod) then
				table.freeze(mod)
			end
			return mod
		end
	else
		-- init.luau: "./" is src/shared, "../../" is the repo root
		loader = function(name: string): any?
			return (require :: any)("../../generated/" .. name)
		end
	end
	local d = Data.new(loader)
	defaultData = d
	return d
end

return Data
