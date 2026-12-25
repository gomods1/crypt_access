-- Only Crypt Access owns this schedule. No game source, channel, gain or pause state is changed.
-- Each beat replaces the previous plan. Recheck the second cue against the clock when it actually fires.
local Audio = require("system.game.Audio")
local Timer = require("system.utils.Timer")

local CueMix = {}
local SOUND_DIR = "mods/CryptAccess/sounds/"
local GAP = 0.035
local lengths = {}
local queue = {}
local freeAt = 0
local deadline = 0
local heard = {}

function CueMix.file(name)
	return SOUND_DIR .. name .. ".ogg"
end

function CueMix.pitch(dy)
	return 2 ^ (math.max(-4, math.min(4, -dy)) * 0.12)
end

local function duration(cue)
	local name = cue.name
	if not lengths[name] then
		local ok, us = pcall(Audio.getLength, CueMix.file(name))
		if ok and us and us > 0 then
			lengths[name] = Timer.microseconds(us)
		end
	end
	-- An unknown length costs the second slot, never the main warning.
	return (lengths[name] or 0.5) / CueMix.pitch(cue.dy)
end

function CueMix.cancel()
	if queue[1] then
		queue = {}
	end
end

function CueMix.reset()
	CueMix.cancel()
	heard = {}
end

local function before(a, b)
	if a.priority ~= b.priority then
		return a.priority < b.priority
	end
	if a.distance ~= b.distance then
		return a.distance < b.distance
	end
	return a.key < b.key
end

-- A one-shot becomes heard only on playback. A suppressed item can still sound after the fight.
-- An adjacent item stays heard while receding. Leaving the radius re-arms it.
function CueMix.plan(candidates, seconds, metronome)
	local nextHeard, choices = {}, {}
	for _, cue in ipairs(candidates) do
		local previous = heard[cue.key]
		if cue.once and (previous == cue.once or (previous == "adjacent" and cue.once == "noticed")) then
			nextHeard[cue.key] = previous
		else
			choices[#choices + 1] = cue
		end
	end
	heard = nextHeard
	table.sort(choices, before)
	local now = Timer.getGlobalTime()
	deadline = now + seconds
	queue = {}
	if metronome then
		queue[1] = { name = "tick", dx = 0, dy = 0, gain = 0.6 }
	end
	local first = choices[1]
	if first then
		queue[#queue + 1] = first
		for i = 2, #choices do
			local second = choices[i]
			if first.combat and not second.combat then
				break
			end
			if first.dx ~= second.dx or first.dy ~= second.dy then
				-- Keep the second enemy in the same part of the rhythm even when the
				-- first alternates between a short grunt and a longer warning.
				second.start = now + math.min(0.26, seconds * 0.5, seconds - duration(second) - GAP - 0.02)
				queue[#queue + 1] = second
				break
			end
		end
	end
end

function CueMix.update(valid, play)
	local cue = queue[1]
	if not cue then
		return
	end
	local now = Timer.getGlobalTime()
	if now < freeAt or (cue.start and now < cue.start) then
		return
	end
	table.remove(queue, 1)
	local length = duration(cue)
	if now >= deadline or (cue.start and now + length + GAP > deadline) then
		CueMix.cancel()
		return
	end
	if not valid(cue) then
		return
	end
	if play(cue.name, cue.dx, cue.dy, cue.gain, cue.flat) then
		freeAt = now + length + (cue.name == "tick" and 0.01 or GAP)
		if cue.once then
			heard[cue.key] = cue.once
		end
	end
end

return CueMix
