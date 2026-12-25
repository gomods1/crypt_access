-- Offline regression for Cues, CueMix, EnemyPattern, World.category and the paused scanner.
-- From the project root, run with LuaJIT or python -c "from lupa.luajit21 import LuaRuntime; LuaRuntime().execute(open('tools/test_cues.lua').read())"
local scripts = "mod/CryptAccess/scripts/"
local modules, hooks = {}, {}
local function mock(name, api) modules[name] = api end
function require(name)
	if not modules[name] then
		local suffix = assert(name:match("^CryptAccess%.(.+)"), name)
		modules[name] = dofile(scripts .. suffix .. ".lua")
	end
	return modules[name]
end
event = setmetatable({}, { __index = function()
	return { add = function(name, order, fn) hooks[name] = fn end }
end })
local now, beat, turn, paused, bard, target, period = 0, 0, 0, false, false, nil, 0.522
local world, tiles, sounds, speech = {}, {}, {}, {}
local function noop() end
local function yes() return true end
local function position() return 0, 0 end
local function wall(x,y) return tiles[x .. "," .. y] end
local options = {cueEnemies=true, cueWarn=1, cueItems=true, cueWalls=true, cueTraps=true}
mock("CryptAccess.Config", {Warn={ADJACENT=1, IN_RANGE=2, OFF=3}, get=function(k) return options[k] end})
mock("CryptAccess.Native", {available=true})
mock("CryptAccess.Keys", {bind=noop})
mock("CryptAccess.Text", {})
mock("CryptAccess.Help", {})
mock("CryptAccess.Rooms", {scanEntries=noop})
mock("CryptAccess.Path", {lastFrontier=noop, nextWaypoint=noop})
mock("CryptAccess.Speech", {say=function(line) speech[#speech+1]=line end, debug=noop})
mock("CryptAccess.World", {
	playerPosition=position, playing=yes, inLevel=yes, inEditor=function() return false end,
	isVisible=function(e) return not e.hidden end,
	isBlocking=wall, isDiggable=function(x,y) return wall(x,y) == "d" end,
	direction=function(x,y) return x .. "," .. y end, name=function(e) return e.name end,
	steps=function(x,y) return math.abs(x)+math.abs(y) end,
})
mock("system.game.Entities", {
	entitiesWithComponents=function() local i=0 return function() i=i+1 return world[i] end end,
	getEntityByID=function(id) for _,e in ipairs(world) do if id==e.id then return e end end end,
})
mock("necro.game.enemy.ai.AI", {Type={IDLE=0,LINEAR=1,PATTERN=2,RANDOM=3,SEEK_BIASED=7}})
mock("necro.game.character.Health", {getCurrentHealth=noop,getMaxHealth=noop})
mock("necro.game.tile.Tile", {})
mock("necro.game.tile.LevelExit", {})
mock("necro.game.item.PriceTag", {})
mock("necro.game.level.CurrentLevel", {})
mock("necro.config.i18n.Translation", {getSessionTranslation=function() return "en_US" end})
mock("necro.client.GameState", {isPaused=function() return paused end})
mock("necro.client.Countdown", {isBeatCountdownActive=function() return target~=nil end,getTargetBeat=function() return target end})
mock("necro.cycles.Turn", {getCurrentTurnID=function() return turn end})
mock("necro.audio.Music", {getEffectivePitch=function() return 1 end})
mock("necro.audio.Beatmap", {getPrimary=function() return {
	isRhythmEffectivelyIgnored=function() return bard end, getMusicBeat=function() return beat end,
	getBeatAt=function(n) return n*period end, getVisualMusicTime=function() return beat*period end,
} end})
mock("system.utils.Timer", {getGlobalTime=function() return now end, microseconds=function(t) return t*1e-6 end})
local lengths = {enemy=180, rest=100, danger=170, tick=60, item=300, trap=180, exit=350, beacon=275, wall=140, wallsolid=140}
local function filename(path) return path:match("sounds/(%w+)%.ogg") end
mock("system.game.Audio", {
	createStaticSource=function(path) return filename(path) end,
	getLength=function(path) return lengths[filename(path)]*1000 end,
	setPosition=noop,setPitch=noop,setAttenuation=noop,setMinimumDistance=noop,setVolume=noop,
	play=function(name) sounds[#sounds+1]={now,name} end,
})
for _,name in ipairs({"tile.Collision","character.Focus","item.Inventory","object.Map","character.Player","vision.Vision"}) do
	mock("necro.game." .. name, {})
end
mock("necro.menu.Menu", {})
local category = dofile(scripts .. "World.lua").category
-- Only the door fixture supplies its own category, standing in for a scanned tile.
modules["CryptAccess.World"].category = function(e) return e.category or category(e) end
local Cues = require("CryptAccess.Cues")
local Scanner = require("CryptAccess.Scanner")
local Buffers = require("CryptAccess.Buffers")
local Pattern = require("CryptAccess.EnemyPattern")
local tick = hooks.cryptAccessCues
local function enemy(id,x,y,delay)
	return {id=id, name="Skeleton", enemy={}, health={health=1,maxHealth=1},
		position={x=x,y=y}, ai={id=7}, beatDelay={counter=delay, interval=2}}
end
local skeleton = enemy(1,-1,0,0)
local slime = enemy(2,2,-1,0)
slime.ai.id,slime.name,slime.aiPattern=2,"Slime2",{index=2,moves={7,3}}
local trap={id=3, name="Trap", trap={},sprite={},visibility={},position={x=0,y=-1}}
local item={id=4, name="Item", item={},position={x=-2,y=1}}
local bomb={id=5, name="Bomb", explosive={},position={x=0,y=0},beatDelay={counter=0}}
local hidden=enemy(9,0,1,0)
hidden.hidden=true
local function advance(expected)
	local start = now
	sounds={}
	for i=0,math.floor(period*100) do
		now=start+i*.01
		tick()
	end
	local names={}
	for _,s in ipairs(sounds) do
		names[#names+1]=s[2]
		if trace then trace(s[1],s[2]) end
	end
	local result=table.concat(names,",")
	assert(result==expected, "beat "..beat.." expected "..expected.." got "..result)
	beat,turn,now=beat+1,turn+1,start+period
end
world={item,slime,hidden,trap,skeleton}
tiles={["1,0"]="s",["0,1"]="d"}
hooks.cryptAccessDoor({tileInfo={isDoor=true,digSound="doorOpen"},flags={},x=0,y=1})
advance("danger,trap")
assert(sounds[2][1]-sounds[1][1] >= .25)
for i=1,5 do
	skeleton.beatDelay.counter=i%2
	slime.position.y=i%2==1 and -1 or 0
	advance(i%2==1 and "rest,enemy" or "danger,enemy")
	assert(sounds[2][1]-sounds[1][1] >= .25)
end
skeleton.beatDelay.counter=0
world={slime,skeleton,bomb}
advance("danger,danger")
assert(Cues.stats().recent[13]=="danger dx=0 dy=0")
period=.28
advance("danger")
period=.522
world={slime,skeleton}
options.cueWarn=3
advance("enemy,enemy")
options.cueWarn=2
advance("danger,danger")
options.metronome=true
advance("tick,danger,danger")
options.metronome=false
options.cueEnemies=false
world={bomb,hidden}
advance("danger")
world={item}
advance("wallsolid,wall")
advance("item")
advance("")
tiles={}
item.position.x=0
advance("item")
item.position.x=-1
advance("")
item.position.x=-2
advance("")
options.cueEnemies=true
world={skeleton,slime,hidden}
tick()
local count=Cues.stats().played
paused=true
now=now+.25
tick()
assert(Cues.stats().played==count)
hooks.cryptAccessEnemyReview()
Buffers.switch(1)
assert(speech[#speech]=="Enemy patterns, 2 items",speech[#speech])
Buffers.move(1)
assert(speech[#speech]:match("Skeleton.*Acts on the next beat.*Acts every 2 beats.*Chases"))
Buffers.move(1)
assert(speech[#speech]:match("Slime2.*up, down"),speech[#speech])
assert(slime.aiPattern.index==2 and not Scanner.selected())
paused=false
hooks.cryptAccessEnemyReview()
assert(Buffers.current()=="details")
beat,target=4,7
advance("")
advance("")
advance("")
advance("danger,danger")
tick()
count=Cues.stats().played
slime.hidden=true
now=now+.29
tick()
assert(Cues.stats().played==count)
target=nil
now=now+1
bard=true
advance("")
advance("danger")
skeleton.stun={counter=1}
advance("rest")
advance("")
skeleton.stun=nil
skeleton.stasis={active=true}
assert(Pattern.nextMove(skeleton)=="Dormant")
skeleton.stasis=nil
skeleton.ai.id=3
assert(Pattern.movement(skeleton)=="Moves at random")
skeleton.ai.id=0
skeleton.hopInPlaceOnIdle={}
assert(Pattern.nextMove(skeleton)=="Stays in place")
slime.aiPattern.moves={1,7,5,3}
assert(Pattern.movement(slime)=="Cycle starting with the next step. down, left, up, right")
slime.aiPattern.moves={1,13}
assert(not Pattern.movement(slime))
world={{category="exit",position={x=0,y=2},name="Door",id=14}}
Scanner.step(1)
Cues.toggleBeacon()
advance("exit")
world={world[1],slime}
slime.hidden=false
advance("danger")
slime.hidden=true
now=now+1
hooks.cryptAccessDoor({tileInfo={isDoor=true,digSound="doorOpen"},flags={},x=0,y=1})
advance("")
advance("exit")
-- Two enemies at equal range keep the same slots as they trade action and rest beats.
Cues.toggleBeacon()
local a,b=enemy(31,-2,0,1),enemy(32,2,0,0)
options.cueWarn=1
world={b,a}
advance("rest,enemy")
a.beatDelay.counter,b.beatDelay.counter=0,1
world={a,b}
advance("enemy,rest")
-- A distant, low pitched second cue would cross the next beat. A high one fits.
bard=false
period=.40
b.position={x=0,y=4}
b.beatDelay.counter=0
advance("enemy")
b.position.y=-4
advance("enemy,enemy")
period=.522
-- The caged Beastmaster in 1-1 carries the enemy schema, including a ready beat counter.
local captive = enemy(11,1,0,0)
captive.name,captive.npcUnlockable,captive.ai.id="Beastmaster",{freed=false},0
assert(category(captive)=="npc" and category(a)=="enemy")
captive.npcUnlockable=nil
captive.enemyPoolNPC={}
assert(category(captive)=="npc")
captive.npcUnlockable={freed=false}
world={captive}
advance("")
assert(#Scanner.build("enemy")==0 and #Scanner.build("npc")==1)
world={a,captive}
paused=true
hooks.cryptAccessEnemyReview()
Buffers.focus({"Details"})
Buffers.switch(1)
assert(speech[#speech]=="Enemy patterns, 1 item")
hooks.cryptAccessScannerReset()
assert(Buffers.current()=="details")
print("OK: priorities, timing, filtering, pause, countdown, Bard, patterns, NPCs and door beacon")
