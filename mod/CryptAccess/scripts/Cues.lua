-- Positional audio cues (template rule 19: each cue sounds where its thing is, relative to the player).
--   Left/right: stereo position from the horizontal offset.  Up/down: pitch (higher = above you,
--   lower = below you).  Distance: volume.
-- Each beat or no-beat turn chooses a main sound and at most one spaced follow-up.
-- The optional tick anchors the beat. CueMix handles timing and suppression of unchanged scenery.

local CueMix = require("CryptAccess.CueMix")
local EnemyPattern = require("CryptAccess.EnemyPattern")
local Music = require("necro.audio.Music")
local Timer = require("system.utils.Timer")
local Turn = require("necro.cycles.Turn")
local Audio = require("system.game.Audio")
local Beatmap = require("necro.audio.Beatmap")
local Countdown = require("necro.client.Countdown")
local Entities = require("system.game.Entities")
local GameState = require("necro.client.GameState")

local Config = require("CryptAccess.Config")
local Native = require("CryptAccess.Native")
local Keys = require("CryptAccess.Keys")
local Speech = require("CryptAccess.Speech")
local Strings = require("CryptAccess.Strings")
local World = require("CryptAccess.World")

local Cues = {}

local stats = { played = 0, last = "" }

--- Debug counters (DevConsole): how many cues played and the last one.
function Cues.stats()
	return stats
end

--- Plays a cue file for a thing at offset (dx, dy) from the player. flat: no distance falloff.
function Cues.play(name, dx, dy, volume, flat)
	if not Native.available then
		return -- no speech setup on this machine: stay silent (see Keys.lua)
	end
	dx, dy = dx or 0, dy or 0
	local ok, id = pcall(Audio.createStaticSource, CueMix.file(name), false, 0)
	if not ok or not id then
		return
	end
	-- Horizontal position on a half circle in front of the listener: fully left at 3 tiles or more.
	local h = math.max(-1, math.min(1, dx / 3))
	local z = -math.sqrt(math.max(0, 1 - h * h))
	local pitch = CueMix.pitch(dy)
	local distance = math.abs(dx) + math.abs(dy)
	local radius = Config.get("cueRadius") or 4
	-- Distance lowers the volume to at most half, so far cues still stand out from the music
	-- (measured with the per-application audio meter, tools/cue_meter.py).
	local falloff = flat and 1 or 1 - math.min(0.5, math.max(0, distance - 1) / (radius + 1))
	pcall(Audio.setVolume, id, (volume or 1) * falloff * (Config.get("cueVolume") or 0.9))
	pcall(Audio.setPitch, id, pitch)
	pcall(Audio.setPosition, id, h, 0, z)
	pcall(Audio.setMinimumDistance, id, 1)
	pcall(Audio.setAttenuation, id, 0)
	if not pcall(Audio.play, id) then
		return
	end
	stats.played = stats.played + 1
	stats.last = string.format("%s dx=%d dy=%d", name, dx, dy)
	stats.recent = stats.recent or {}
	table.insert(stats.recent, stats.last)
	if #stats.recent > 20 then
		table.remove(stats.recent, 1)
	end
	return true
end

--- Plays a non-positional cue (freeze, metronome).
function Cues.playCentered(name, volume)
	CueMix.cancel()
	Cues.play(name, 0, 0, volume)
end

local beacon = { active = false }

-- Priorities are shared across families. The distance and stable key break ties within each tier.
local DUE_BOMB, ADJACENT_READY, BOMB, ADJACENT, NEAR_TRAP = 1, 2, 3, 4, 5
local WARNING, ENEMY, TRAP, BLOCKER, SOLID_WALL, GUIDE, DIGGABLE_WALL, ITEM = 6, 7, 8, 9, 10, 11, 12, 13
local doorUntil = 0

local function add(list, name, dx, dy, gain, priority, id, once)
	local cue = {
		name = name, dx = dx, dy = dy, gain = gain, priority = priority,
		distance = math.abs(dx) + math.abs(dy), id = id, combat = priority <= TRAP,
		-- An enemy's key stays the same when its cue changes from a growl to a grunt.
		key = id and ("entity:" .. id) or name, once = once and (dx .. "," .. dy),
	}
	list[#list + 1] = cue
	return cue
end

local function enemySound(e, distance)
	local counter, state = EnemyPattern.timing(e)
	if state then
		return "rest", BLOCKER
	end
	local warn = Config.get("cueWarn")
	local ready = counter == 0
	local alert = ready and (warn == Config.Warn.IN_RANGE or (warn == Config.Warn.ADJACENT and distance == 1))
	local name = alert and "danger" or (counter and counter > 0) and "rest" or "enemy"
	if distance == 1 then
		return name, ready and ADJACENT_READY or ADJACENT
	end
	return name, alert and WARNING or ENEMY
end

local function nearby(list, px, py)
	local radius = Config.get("cueRadius") or 4
	local enemies, items, traps = Config.get("cueEnemies"), Config.get("cueItems"), Config.get("cueTraps")
	local range = math.max(radius, 2)
	for e in Entities.entitiesWithComponents({ "position" }) do
		local dx, dy = e.position.x - px, e.position.y - py
		local d = math.abs(dx) + math.abs(dy)
		if d <= range and (e.health or e.item or e.explosive or e.trap) and World.isVisible(e) then
			local category = World.category(e)
			if e.explosive and d <= radius then
				local due = e.beatDelay and e.beatDelay.counter == 0
				add(list, "danger", dx, dy, 1, due and DUE_BOMB or BOMB, e.id)
			elseif traps and category == "trap" and e.trap and not e.explosive and d <= 2 then
				add(list, "trap", dx, dy, 0.8, d <= 1 and NEAR_TRAP or TRAP, e.id, true)
			elseif d > 0 and d <= radius then
				if enemies and category == "enemy" then
					local name, priority = enemySound(e, d)
					add(list, name, dx, dy, 1, priority, e.id, priority == BLOCKER)
				elseif items and category == "item" and e.id ~= beacon.id then
					local item = add(list, "item", dx, dy, 0.6, ITEM, e.id)
					item.once = d == 1 and "adjacent" or "noticed"
				end
			end
		end
	end
end

-- Resolve the target even when a warning takes its slot. Arrival and loss must never wait for quiet.
local function beaconCue(list, px, py)
	if not beacon.active then
		return
	end
	if beacon.id then
		local e = Entities.getEntityByID(beacon.id)
		if not e or not e.position then
			beacon.active, beacon.id = false, nil
			Speech.say(Strings.get("beacon.lost"), false)
			return
		end
		beacon.x, beacon.y = e.position.x, e.position.y
	end
	if beacon.x == px and beacon.y == py then
		beacon.active, beacon.id = false, nil
		Speech.say(Strings.get("beacon.arrived"), false)
		return
	end
	local ok, x, y = pcall(require("CryptAccess.Path").nextWaypoint, beacon.x, beacon.y)
	if not ok or not x then
		x, y = beacon.x, beacon.y
	end
	local cue = add(list, beacon.sound, x - px, y - py, 1.2, GUIDE)
	cue.targetX, cue.targetY = beacon.x, beacon.y
end

local SIDES = { { 0, -1 }, { 1, 0 }, { 0, 1 }, { -1, 0 } }

local function walls(list, px, py)
	if not Config.get("cueWalls") then
		return
	end
	for _, side in ipairs(SIDES) do
		local x, y = px + side[1], py + side[2]
		if World.isBlocking(x, y) then
			local dig = World.isDiggable(x, y)
			local cue = add(list, dig and "wall" or "wallsolid", side[1] * 3, side[2] * 2, 0.8,
				dig and DIGGABLE_WALL or SOLID_WALL, nil, true)
			cue.key = cue.key .. ":" .. cue.once
			cue.flat = true
		end
	end
end

-- Dig.lua plays the native door sound here. Give its attack room without touching game audio.
event.tileDig.add("cryptAccessDoor", { order = "sound", sequence = 50 }, function(ev)
	if (ev.tileInfo.isDoor or ev.tileInfo.isLocked) and ev.tileInfo.digSound and not ev.flags.silent then
		local px, py = World.playerPosition()
		if px and math.abs(ev.x - px) + math.abs(ev.y - py) <= 1 then
			doorUntil = Timer.getGlobalTime() + 0.35
		end
	end
end)

local originX, originY

local function stillValid(cue)
	if cue.name == "tick" then
		return true
	end
	if not cue.combat and Timer.getGlobalTime() < doorUntil then
		return false
	end
	local px, py = World.playerPosition()
	if px ~= originX or py ~= originY then
		return false
	end
	if cue.priority == GUIDE then
		if not beacon.active or cue.targetX ~= beacon.x or cue.targetY ~= beacon.y then
			return false
		end
		if not beacon.id then
			return true
		end
		local target = Entities.getEntityByID(beacon.id)
		return target and target.position and target.position.x == cue.targetX and target.position.y == cue.targetY
	elseif cue.flat then
		local x, y = px + cue.dx / 3, py + cue.dy / 2
		return World.isBlocking(x, y) and World.isDiggable(x, y) == (cue.name == "wall")
	end
	local e = Entities.getEntityByID(cue.id)
	if not e or not e.position or e.position.x ~= px + cue.dx or e.position.y ~= py + cue.dy
			or not World.isVisible(e) then
		return false
	end
	local category = World.category(e)
	if e.explosive then
		return cue.name == "danger"
	elseif category == "enemy" then
		return cue.name == enemySound(e, cue.distance)
	end
	return category == cue.name
end

function Cues.onBeat(seconds)
	if not Native.available or not World.playing() or GameState.isPaused() then
		return
	end
	originX, originY = World.playerPosition()
	local list = {}
	beaconCue(list, originX, originY)
	nearby(list, originX, originY)
	walls(list, originX, originY)
	CueMix.plan(list, seconds or 0.55, Config.get("metronome"))
	CueMix.update(stillValid, Cues.play)
end

local lastBeat, lastTurn

event.tick.add("cryptAccessCues", { order = "sound", sequence = 50 }, function()
	if not Native.available or not World.playing() or GameState.isPaused() then
		CueMix.cancel()
		return
	end
	local map = Beatmap.getPrimary()
	if not map or map.isRhythmEffectivelyIgnored() then
		-- Bard also takes turns by attacking or digging without changing position.
		local turn = Turn.getCurrentTurnID()
		local advanced = lastTurn and turn > lastTurn
		lastTurn, lastBeat = turn, nil
		if advanced then
			Cues.onBeat()
		else
			CueMix.update(stillValid, Cues.play)
		end
		return
	end
	lastTurn = nil
	local beat = math.floor(map.getMusicBeat())
	local jumped = lastBeat and (beat < lastBeat or beat > lastBeat + 1)
	local changed = beat ~= lastBeat
	lastBeat = beat
	local target = Countdown.isBeatCountdownActive() and Countdown.getTargetBeat()
	if jumped or (type(target) == "number" and beat < target) then
		CueMix.cancel()
	elseif changed then
		-- Beatmap time is in song seconds. Convert the remaining fraction to real time.
		local left = map.getBeatAt(beat + 1) - map.getVisualMusicTime()
		local speed = Music.getEffectivePitch()
		Cues.onBeat(left > 0 and speed > 0 and left / speed or 0.25)
	else
		CueMix.update(stillValid, Cues.play)
	end
end)

--- B follows the more recent scanner selection or unexplored route.
function Cues.toggleBeacon()
	if beacon.active then
		beacon.active, beacon.id = false, nil
		Speech.say(Strings.get("beacon.off"), true)
		return
	end
	local Scanner = require("CryptAccess.Scanner")
	local Path = require("CryptAccess.Path")
	local target = Scanner.selected()
	local unexplored = Path.lastFrontier()
	if unexplored and (not target or (unexplored.time or 0) > Scanner.selectedTime()) then
		target = unexplored
	end
	if not target then
		Speech.say(Strings.get("beacon.noTarget"), true)
		return
	end
	beacon.active = true
	beacon.id = target.id
	beacon.x, beacon.y = target.x, target.y
	beacon.sound = target.category == "exit" and "exit" or "beacon"
	Speech.say(Strings.get("beacon.on", { name = target.name }), true)
end

event.gameStateLevel.add("cryptAccessBeaconReset", { order = "resetLevelVariables", sequence = 52 }, function()
	CueMix.reset()
	lastBeat, lastTurn, doorUntil = nil, nil, 0
	beacon.active, beacon.id = false, nil
end)

Keys.bind({ key = "b", id = "beacon", when = World.playing, fn = Cues.toggleBeacon })

return Cues
