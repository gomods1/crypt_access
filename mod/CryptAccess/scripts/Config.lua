-- Crypt Access settings. They are game settings (necro.config.Settings, user scope), so they appear
-- in the game's own settings menus, are saved by the game and need no file editing.

local Settings = require("necro.config.Settings")
local Enum = require("system.utils.Enum")

local Strings = require("CryptAccess.Strings")

local Config = {}

local function name(key)
	return Strings.get("setting." .. key)
end

-- The game lists a mod's settings under Options, Mod options, but hides that whole group from players
-- without the Synchrony DLC (SettingsGroups.lua: layerVisibility needs config.multiplayer, and Config.lua
-- sets that from platformDLC.isOwned("Synchrony")). GitHub issue 1. This action's treeKey has no parent
-- group, so it is a row of Options itself for everyone, like the game's "Reassign controls".
openSettings = Settings.user.action({
	id = "openSettings",
	treeKey = "cryptAccess",
	name = "Crypt Access",
	order = 110,
	action = function()
		-- Required here, not at the top: this script loads at preload, before the game's menus.
		require("necro.menu.settings.SettingsMenu").open({
			prefix = "mod.CryptAccess",
			title = "Crypt Access",
			submenu = true,
		})
	end,
})

cueEnemies = Settings.user.bool({
	id = "cues.enemies",
	name = name("cueEnemies"),
	default = true,
})
-- When an enemy that acts on the next beat plays the "danger" sound instead of "enemy" (user, 2026-11-26:
-- hearing it at any distance helps to ambush enemies).
Config.Warn = Enum.sequence({
	ADJACENT = Enum.entry(1, { name = name("cueWarn.adjacent") }),
	IN_RANGE = Enum.entry(2, { name = name("cueWarn.inRange") }),
	OFF = Enum.entry(3, { name = name("cueWarn.off") }),
})
cueWarn = Settings.user.enum({
	id = "cues.enemyWarning",
	name = name("cueWarn"),
	enum = Config.Warn,
	default = Config.Warn.ADJACENT,
})
cueItems = Settings.user.bool({
	id = "cues.items",
	name = name("cueItems"),
	default = true,
})
cueTraps = Settings.user.bool({
	id = "cues.traps",
	name = name("cueTraps"),
	default = true,
})
cueWalls = Settings.user.bool({
	id = "cues.walls",
	name = name("cueWalls"),
	default = true,
})
cueRadius = Settings.user.number({
	id = "cues.radius",
	name = name("cueRadius"),
	default = 4,
	minimum = 1,
	maximum = 9,
})
cueVolume = Settings.user.percent({
	id = "cues.volume",
	name = name("cueVolume"),
	default = 0.9,
})
metronome = Settings.user.bool({
	id = "cues.metronome",
	name = name("metronome"),
	default = false,
})
speakHits = Settings.user.bool({
	id = "speech.hits",
	name = name("speakHits"),
	default = true,
})
speakPositions = Settings.user.bool({
	id = "speech.positions",
	name = name("speakPositions"),
	default = true,
})
autoFreeze = Settings.user.bool({
	id = "freeze.onLevelStart",
	name = name("autoFreeze"),
	default = false,
})

tutorialHints = Settings.user.bool({
	id = "tutorial.hints",
	name = name("tutorialHints"),
	default = true,
})

speakChat = Settings.user.bool({
	id = "speech.chat",
	name = name("speakChat"),
	default = true,
})

describeCutscenes = Settings.user.bool({
	id = "describe.cutscenes",
	name = name("describeCutscenes"),
	default = true,
})

describeNew = Settings.user.bool({
	id = "describe.newEnemies",
	name = name("describeNew"),
	default = true,
})

describeCombat = Settings.user.bool({
	id = "describe.combat",
	name = name("describeCombat"),
	default = true,
})

describeScenes = Settings.user.bool({
	id = "describe.scenes",
	name = name("describeScenes"),
	default = true,
})

-- Kinds of enemies already described when first seen (space separated type families), kept across
-- launches so each kind is described once. Hidden: it is not a choice for the player.
describeSeen = Settings.user.string({
	id = "describe.seen",
	default = "",
	visibility = Settings.Visibility.HIDDEN,
})

--- Remembers that a family of enemies was described (assigning the setting global saves it).
function Config.markSeen(family)
	local seen = describeSeen or ""
	if not (" " .. seen .. " "):find(" " .. family .. " ", 1, true) then
		describeSeen = seen == "" and family or (seen .. " " .. family)
	end
end

function Config.wasSeen(family)
	return (" " .. (describeSeen or "") .. " "):find(" " .. family .. " ", 1, true) ~= nil
end

--- Current values (read live each time; the game updates the globals when a setting changes).
function Config.get(key)
	if key == "cueEnemies" then
		return cueEnemies
	elseif key == "cueWarn" then
		return cueWarn
	elseif key == "cueItems" then
		return cueItems
	elseif key == "cueTraps" then
		return cueTraps
	elseif key == "cueWalls" then
		return cueWalls
	elseif key == "cueRadius" then
		return cueRadius
	elseif key == "cueVolume" then
		return cueVolume
	elseif key == "metronome" then
		return metronome
	elseif key == "speakHits" then
		return speakHits
	elseif key == "speakPositions" then
		return speakPositions
	elseif key == "autoFreeze" then
		return autoFreeze
	elseif key == "tutorialHints" then
		return tutorialHints
	elseif key == "speakChat" then
		return speakChat
	elseif key == "describeCutscenes" then
		return describeCutscenes
	elseif key == "describeNew" then
		return describeNew
	elseif key == "describeCombat" then
		return describeCombat
	elseif key == "describeScenes" then
		return describeScenes
	end
end

return Config
