-- Offline regression for GitHub issue 1: Crypt Access must be reachable from Options without the Synchrony DLC.
-- Runs the game's real Settings, SettingsStorage, SettingsGroups and SettingsMenu (game/src, from
-- tools/extract_game.ps1) with our real Config.lua; everything around them is stubbed.
-- From the project root, run with LuaJIT 2.1 or the same lupa one-liner as test_cues.lua.

local MOD = "CryptAccess"
local REAL = {
	["core.CoreUtils"] = true,
	["system.utils.Utilities"] = true,
	["system.utils.Enum"] = true,
	["necro.config.Settings"] = true,
	["necro.config.SettingsStorage"] = true,
	["necro.config.SettingsGroups"] = true,
	["necro.menu.settings.SettingsMenu"] = true,
}

local function readScript(name)
	local file = name:gsub("%.", "/") .. ".lua"
	local paths = { "game/src/patch/scripts/" .. file, "game/src/base/" .. file }
	if name:match("^" .. MOD) then
		paths = { "mod/CryptAccess/scripts/" .. name:match("%.(.+)$") .. ".lua" }
	end
	for _, path in ipairs(paths) do
		local f = io.open(path, "rb")
		if f then
			local text = f:read("*a"):gsub("^\239\187\191", "")
			f:close()
			return assert(loadstring(text, "@" .. path))
		end
	end
	error("no source for " .. name)
end

-- A module we do not care about: any member is callable and gives the stub back.
local stub = setmetatable({}, { __call = function(self) return self end, __concat = function() return "" end })
getmetatable(stub).__index = function() return stub end

local function options(multiplayer)
	local modules, handlers, loading = {}, {}, nil
	local registry, names = {}, {}
	local opened = {}

	-- The parts of system.utils.DynamicGlobal that SettingsStorage uses.
	local pending = {}
	modules["system.utils.DynamicGlobal"] = { new = function(opts)
		local api = {}
		local function add(name, data)
			registry[name] = data
			names[#names + 1] = name
			return name
		end
		function api.new(id, _, data)
			local marker = {}
			pending[marker] = function(globalName) add(opts.nameFormat(id, globalName, opts), data) end
			return marker
		end
		function api.define(id, _, data) return add(id, data) end
		function api.list() return names end
		function api.getData(name) return registry[name] end
		function api.getValue() end
		function api.setValue() end
		return api
	end }
	modules["necro.config.Config"] = { multiplayer = multiplayer, osDesktop = true, dev = false }
	modules["system.mod.ScriptMetaInfo"] = {
		getLoadingScript = function() return loading end,
		getNamespace = function() return loading and loading:match("^" .. MOD) end,
		prefixWithNamespace = tostring,
	}
	modules["system.i18n.Localization"] = {
		get = function(_, default) return default end,
		textToKey = function(text) return text end,
	}
	modules["necro.menu.Menu"] = setmetatable({
		open = function(name, arg) opened[#opened + 1] = { name = name, arg = arg } end,
		isTouchControlActive = function() return false end,
	}, { __index = function() return stub end })
	modules["necro.menu.generic.SliderMenu"] = { createEntry = function() return {} end }
	modules["necro.config.i18n.TextFormat"] = {
		CURSOR = "", checkbox = tostring, highlightSearchQuery = function(text) return text end,
	}
	modules["CryptAccess.Strings"] = { get = function(key) return key end }

	local shared = setmetatable({
		event = setmetatable({}, { __index = function(_, eventName)
			return { add = function(name, _, fn) handlers[eventName .. "/" .. name] = fn end }
		end }),
		L = setmetatable({ format = string.format, prefix = function() end }, { __call = function(_, text) return text end }),
		script = { persist = function(make) return make() end },
		log = { info = function() end, warn = function() end },
	}, { __index = _G })

	local function load(name)
		if modules[name] == nil then
			if REAL[name] or name == "CryptAccess.Config" then
				local vars = {}
				local env = setmetatable({}, {
					__index = function(_, key)
						if vars[key] ~= nil then return vars[key] end
						return shared[key]
					end,
					__newindex = function(_, key, value)
						if pending[value] then
							pending[value](key)
							pending[value] = nil
							value = nil
						end
						vars[key] = value
					end,
				})
				-- Settings and SettingsStorage require each other; the engine hands out lazy proxies.
				local proxy, real = {}, nil
				modules[name] = setmetatable(proxy, { __index = function(_, key) return real and real[key] end })
				local outer = loading
				loading = name
				real = setfenv(readScript(name), env)()
				loading = outer
			elseif name:match("^table%.") or name:match("^string%.") or name == "debug" then
				modules[name] = require(name)
			else
				modules[name] = stub
			end
		end
		return modules[name]
	end
	shared.require = load

	load("necro.config.SettingsStorage")
	load("necro.config.SettingsGroups")
	local settingsMenu = load("necro.menu.settings.SettingsMenu")
	load("CryptAccess.Config")
	-- What ModSettings.lua registers for every loaded mod.
	local Settings = load("necro.config.Settings")
	load("necro.config.SettingsStorage").registerVirtual({
		order = 0, id = "mod." .. MOD, name = "Crypt Access", type = Settings.Type.NONE,
		layerSet = { [Settings.Layer.LOCAL] = true }, visibility = Settings.Visibility.VISIBLE,
	})

	local function show(args)
		local ev = { arg = settingsMenu.getMenuArgs(args) }
		handlers["menu/settings"](ev)
		local byID, labels = {}, {}
		for _, entry in ipairs(ev.menu.entries) do
			if entry.id then
				byID[entry.id] = entry
				labels[#labels + 1] = type(entry.label) == "function" and entry.label() or entry.label
			end
		end
		return ev.menu, byID, labels
	end
	return show, opened
end

for _, multiplayer in ipairs({ true, false }) do
	local dlc = multiplayer and "with Synchrony" or "without Synchrony"
	local show, opened = options(multiplayer)
	local _, root, labels = show()
	print(dlc .. ", Options: " .. table.concat(labels, ", "))
	-- The game's own rule, and the reason for the issue. If this ever fails, the game changed.
	assert((root["mod"] ~= nil) == multiplayer, dlc .. ": Mod options")

	local entry = assert(root["mod.CryptAccess.openSettings"], dlc .. ": no Crypt Access row in Options")
	assert(entry.label() == "Crypt Access", entry.label())
	assert(entry.enableIf == nil or entry.enableIf == true, dlc .. ": row disabled")
	assert(labels[#labels - 1] == "Crypt Access", dlc .. ": the row is last, just before Done")

	entry.action()
	assert(#opened == 1 and opened[1].name == "settings", dlc .. ": opens the settings menu")
	local menu, page, pageLabels = show(opened[1].arg)
	print(dlc .. ", " .. menu.label .. ": " .. (#pageLabels - 1) .. " settings")
	assert(menu.label == "Crypt Access")
	for _, id in ipairs({ "cues.enemies", "cues.enemyWarning", "cues.volume", "cues.metronome", "speech.hits",
		"freeze.onLevelStart", "tutorial.hints", "speech.chat", "describe.scenes" }) do
		assert(page["mod.CryptAccess." .. id], dlc .. ": missing " .. id)
	end
	assert(not page["mod.CryptAccess.describe.seen"], dlc .. ": hidden setting shown")
	assert(not page["mod.CryptAccess.openSettings"], dlc .. ": the row must not list itself")
	assert(#pageLabels - 1 == 17, dlc .. ": expected 17 settings, got " .. (#pageLabels - 1))
end
print("settings menu ok")
