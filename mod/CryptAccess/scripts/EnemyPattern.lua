-- Read the current instance only. AI.getAction runs pre-AI handlers, changes state and can consume RNG.
local AI = require("necro.game.enemy.ai.AI")
local Strings = require("CryptAccess.Strings")

local EnemyPattern = {}
local directionNames = {
	"dirname.right", "dirname.upRight", "dirname.up", "dirname.upLeft",
	"dirname.left", "dirname.downLeft", "dirname.down", "dirname.downRight",
}

function EnemyPattern.direction(value)
	local key = directionNames[value]
	return key and Strings.get(key)
end

-- One test for both the danger sound and the spoken countdown. Freeze ticks down before actability.
-- IDLE alone is insufficient: a headless skeleton uses IDLE with a charge override.
function EnemyPattern.timing(e)
	if e.stasis and e.stasis.active then
		return nil, "pattern.dormant"
	elseif e.stun and e.stun.counter > 0 then
		return nil, "detail.stunned"
	elseif e.freezablePreventActions and e.freezable and
			(e.freezable.permanent or e.freezable.remainingTurns > 1) then
		return nil, "pattern.frozen"
	elseif e.ai and e.ai.id == AI.Type.IDLE and e.hopInPlaceOnIdle then
		return nil, "pattern.stationary"
	end
	if e.beatDelay then
		return e.beatDelay.counter
	end
end

function EnemyPattern.nextMove(e)
	local counter, state = EnemyPattern.timing(e)
	if state then
		return Strings.get(state)
	elseif counter == 0 then
		return Strings.get("detail.actsNext")
	elseif counter and counter > 0 then
		return Strings.get("detail.actsIn", { n = counter + 1 })
	end
end

function EnemyPattern.pace(e)
	local interval = e.beatDelay and e.beatDelay.interval
	if not e.ai or e.ai.id == AI.Type.IDLE or not interval or interval < 1 then
		return
	end
	if interval == 1 then
		return Strings.get("detail.movesEveryBeat")
	end
	return Strings.get("detail.movesEvery", { n = interval })
end

-- Pattern.lua advances the index on a move, item or spell. A blocked step can repeat.
-- Describe the cycle starting at the actual index, never promise a future destination.
function EnemyPattern.movement(e)
	if e.charge and e.charge.active then
		local dir = EnemyPattern.direction(e.charge.direction)
		return dir and Strings.get("pattern.charge", { dir = dir })
	end
	local id = e.ai and e.ai.id
	local kind = AI.Type
	if id == kind.PATTERN and e.aiPattern then
		local moves, index = e.aiPattern.moves, e.aiPattern.index
		if not moves or not index or index < 1 or index > #moves then
			return
		end
		local parts = {}
		for offset = 0, #moves - 1 do
			local dir = EnemyPattern.direction(moves[(index + offset - 1) % #moves + 1])
			if not dir then
				return -- a mixed spell/item pattern cannot be read as a walking route
			end
			parts[#parts + 1] = dir
		end
		return Strings.get("pattern.cycle", { moves = Strings.join(parts) })
	elseif id == kind.LINEAR and e.facingDirection then
		local dir = EnemyPattern.direction(e.facingDirection.direction)
		return dir and Strings.get("pattern.linear", { dir = dir })
	elseif id == kind.RANDOM then
		return Strings.get("pattern.random")
	elseif id == kind.SEEK_BIASED then
		return Strings.get("pattern.orthogonal")
	elseif id == kind.SEEK or id == kind.SEEK_L2 or id == kind.SEEK_LAZY or id == kind.LIQUID_SEEK then
		return Strings.get("pattern.seek")
	elseif id == kind.FLEE or id == kind.FLEE_DIGGING then
		return Strings.get("pattern.flee")
	end
end

return EnemyPattern
