# Results (13 Dec 2026)

Level 11 vs level 10, the built ROM, 480 unseen matches of 60 seconds, 12 original
characters as mirrors, Final Destination and Dream Land, both ports:

|                    | Level 11 | Level 10 |
|--------------------|---------:|---------:|
| KOs scored         |      442 |      387 |
| Total damage dealt |   74,958 |   72,450 |

Level 11 finished ahead on score in 54% of matches. Average score (damage difference
plus 150 per KO difference) was +22.4 with a standard error of 7.9: a **small but
measurable** edge over level 10.

The same matches with only punishing and edge guarding switched off scored 13.8 lower
(standard error 7.2), so most of the gain is probably theirs, but that part on its own
is borderline.

How often they trigger: 416 punishes and 27 edge guard attacks in 480 matches. Edge
guarding is rare enough to make little difference. Walking to the ledge to wait did not
help in testing, so the trained settings only attack.

Training: the shield, DI and move weight numbers, 7 generations of 192 matches; then the
punish and edge guard numbers, 7 generations of 256 matches.

Not tested: real N64 hardware, the Windows bass.exe build, team battles, Tag Team
respawn, added characters in matches, and play against humans.

# Level 12 (REM) results (13 Dec 2026)

The built ROM, 240 matches of 60 seconds per row on the same unseen scenarios, mirror
characters. "Score" is damage difference plus 150 per KO difference.

| Match          | Average score | Finished ahead | KOs for / against | Damage dealt / taken |
|----------------|--------------:|---------------:|------------------:|---------------------:|
| REM vs lv 10   | +107.8 ±10.7  | 75%            | 273 / 160         | 42,256 / 33,333      |
| REM vs lv 11   |  +77.6 ±11.2  | 66%            | 258 / 182         | 41,304 / 34,072      |
| lv 11 vs lv 10 |  +17.1 ±11.2  | 51%            | 232 / 211         | 37,423 / 36,480      |

Levels 10 and 11 play exactly as before: 48 of 48 matches were identical on the old and
new ROM.

Where the strength comes from: cutting attack cooldown, mostly. Without it REM lost to
level 10 in testing. Dodging matters much less: on matched tests it lowered the damage
REM took by only about 2% to 7%, because most hits on REM land while it is jumping or
attacking and cannot shield. Rolling and air drifting made it take more hits and are off.

Not tested: real hardware or an Android emulator, team battles, Tag Team respawn, added
characters in matches, projectile-heavy match-ups on their own, and play against humans.
