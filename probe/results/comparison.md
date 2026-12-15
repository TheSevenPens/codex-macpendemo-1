# Three Wacom pens on the same Cintiq

With AppKit coalescing disabled, the **Pro Pen 2 delivered 46.5% more events than the Art Pen**. The **Pro Pen 3 delivered 23.3% more than the Pro Pen 2** and 80.7% more than the Art Pen. This order held in every unmerged movement round. With coalescing enabled, the means were within one event per second of each other.

## Movement on a 60 Hz display

Metric | Art Pen KP701E | Pro Pen 2 | Pro Pen 3 ACP500
---|---:|---:|---:
Merging on, rounds 1–2 (16 s) | 58.06/s | 58.69/s | 59.00/s
Merging off, rounds 5–8 (32 s) | 116.38/s | 170.50/s | 210.28/s
Events with merging off | 3,724 | 5,456 | 6,729
Peak one-second bin, merging off | 120 | 180 | 232
Mean arrivals per display callback, merging off | 1.94 | 2.84 | 3.50
Most common arrivals per callback, merging off | 2 | 3 | 4

All runs used the [guided v2 protocol](../GUIDED-SESSION.md) on a Wacom DTH246 at about 60 Hz on macOS 27.2.1. Each row below counts tablet-subtype drags over the full eight seconds after GO, including pauses. Every counted drag had its own event timestamp within that round. There were no standalone tablet point events. The stationary pressure exercise and eraser are excluded from movement averages.

Round | Exercise | Merging | Art Pen | Pro Pen 2 | Pro Pen 3
---|---|---|---:|---:|---:
1 | Circle | On | 466 | 475 | 473
2 | Zigzag | On | 463 | 464 | 471
3 | Pressure and tilt in place | On | 62 | 47 | 26
4 | Eraser | On | 475 | 467 | Unavailable
5 | Circle | Off | 917 | 1,387 | 1,647
6 | Zigzag | Off | 930 | 1,356 | 1,758
7 | Circle | Off | 935 | 1,367 | 1,636
8 | Zigzag | Off | 942 | 1,346 | 1,688

## Timing and axes

Metric | Art Pen | Pro Pen 2 | Pro Pen 3
---|---:|---:|---:
Tablet events, seven shared rounds | 4,715 | 6,442 | 7,699
Median timestamp to app arrival, shared rounds | 10.55 ms | 9.21 ms | 10.46 ms
Late callbacks, shared rounds | 0 / 3,360 | 2 / 3,359 | 0 / 3,360
Median latest arrival to presentation, round 6 | 32.34 ms | 48.95 ms | 32.20 ms
Median latest arrival to presentation, round 8 | 32.34 ms | 32.28 ms | 32.21 ms
Rotation in shared rounds | 330 distinct values | Constant zero | Constant zero

Both late callbacks occurred in Pro Pen 2 round 5 (25.24 and 30.37 ms against a 25.02 ms threshold). The preceding callbacks logged 0.18 and 0.21 ms of CPU work. The logs cannot identify the cause. Round 6 used Stage 0’s three drawables, display sync on and transactions off. Round 8 enabled transactions. The extra refresh in Pro Pen 2 round 6 did not persist in round 8. Presentation tracks the newest dot shown, not every arrival or physical scanout.

All pens delivered changing pressure and both tilt axes. The smallest observed pressure increment was about 1/255 for each. Only the Art Pen showed varying rotation. The test did not isolate barrel roll. Eraser proximity was recorded for the Art Pen and Pro Pen 2. The Pro Pen 3 had no eraser and its skip counts as unavailable.

## Interpretation and evidence

Use every incoming sample for stroke geometry and draw once per frame. A fixed cap of four readings would still drop data. One Pro Pen 3 callback accumulated eight readings.

These are AppKit delivery measurements. Input Monitoring was unavailable, so the raw tablet report rates remain unknown. The participant identified each pen and performed one session per pen. The motions were guided but hand-drawn. The Pro Pen 3 session resumed after round 3 to add the eraser skip. Layer settings varied by round and were matched across pens.

* Art Pen KP701E — [measurements](session.md) · [raw log](session.tsv)
* Pro Pen 2 — [measurements](pro-pen-2.md) · [raw log](pro-pen-2.tsv)
* Pro Pen 3 ACP500 — [measurements](pro-pen-3.md) · [raw log](pro-pen-3.tsv)
