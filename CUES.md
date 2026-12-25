# Crypt Access cues, v0.5.0

## What to listen for

The first positional sound marks the most urgent thing on that beat. Track its direction through
successive beats. A second source can sound in the gap. A missing second sound tells you nothing
about how many enemies are present. Space, then Control plus Right from Details, then Control
plus Up reviews each visible enemy, including those outside sound range.

- A full growl locates an enemy. A brief grunt marks a waiting beat or an inactive enemy.
  An adjacent enemy ready to act gives the high double beep by default. Change the range of
  that beep with Enemy about to act sound. The beep signals readiness, which can mean movement.
- A lit bomb shares the double beep. Speech gives the position and fuse on discovery.
- A trap clacks when its offset changes within two tiles. A new solid side knocks.
  A diggable side crunches. C reads the four sides whenever you need them.
- An item chimes once on discovery and again if you approach to one tile. After you leave
  sound range and return, you can hear it again.
- B guides from a route waypoint. Doors and exits use a gust, other targets a sonar ping.
  The beacon keeps tracking during danger and can announce arrival or loss while quiet.
- The optional woodblock marks the beat before the first position. Falling and rising sweeps
  confirm Space. The game plays the count-in.

## Implementation

- The exact genny-reloaded requests for all twelve sounds are the matching `out` entries
  in [tools/cues/batch.json](tools/cues/batch.json). [tools/make_sounds.py](tools/make_sounds.py)
  renders the batch and converts the WAVs to mono Vorbis. The 100 ms `rest` growl uses size 0.8,
  seed 11, a 120 Hz high pass and a 25 ms fade. It keeps the same pitch mapping as `enemy`.
- `Cues.play` pans on a unit half circle, reaching the left or right edge at three columns.
  Each row up multiplies pitch by 2 to the power 0.12, each row down reverses it, capped at
  four rows. Distance attenuation bottoms out at half gain. Adjacent walls retain their
  original full side pan, two-row pitch shift and flat gain of 0.8.
- `Cues.onBeat` uses distance and stable entity IDs within urgency groups. Due bombs,
  adjacent ready enemies and other lit bombs rank first. Next come adjacent enemies and traps,
  ranged warnings, other active enemies and other traps. Those cues exclude the beacon, walls,
  items and inactive enemies for the beat. A nearby door opening defers those background cues
  for 350 ms. Only mod-created sources are configured.
- `CueMix.plan` and `CueMix.update` use the file length divided by pitch, a 35 ms gap
  (10 ms after a tick) and the remaining time on the game clock. The second slot aims for
  half a beat, capped at 260 ms, and is dropped if it cannot finish. No queue survives a
  pause, count-in, beat jump or level change. In no-beat mode the next turn supersedes the
  plan, with a 550 ms maximum scheduling window. A rapid turn can wait for an earlier sound
  to finish.

## Checks

Run the following offline from the project root with Python and Lupa installed.

```powershell
python -c "from lupa.luajit21 import LuaRuntime; LuaRuntime().execute(open('tools/test_cues.lua').read())"
```

In the tutorial, target a door with B and approach a blue slime from the side. Listen for
the grunt alternating with a growl or warning. Freeze and compare the reported cycle with
the next change in pitch. After the encounter the beacon should return if the target remains.
See [NOTEBOOK.md](NOTEBOOK.md) for recording results and remaining checks.
