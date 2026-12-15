# Wacom Art Pen and Pro Pen 3 on the same Cintiq

With AppKit coalescing disabled, the Pro Pen 3 delivered **80.7% more pen events** across the four moving rounds. With coalescing enabled the two pens were within one event per second of each other.

Both runs used the [same guided v2 protocol](../GUIDED-SESSION.md) on a Wacom DTH246 at about 60 Hz on macOS 27.2.1. The participant identified the pens. [Art Pen KP701E measurements](session.md) · [Art Pen log](session.tsv) · [Pro Pen 3 ACP500 measurements](pro-pen-3.md) · [Pro Pen 3 log](pro-pen-3.tsv)

## Seven common rounds

Each row covers eight seconds after GO. Rates include pauses. Round 4 used the Art Pen’s eraser and was explicitly skipped on the Pro Pen 3. The stationary pressure exercise generates few movement events and is excluded from both movement averages.

Round | Exercise | Merging | Art Pen events | Pro Pen 3 events
---|---|---|---:|---:
1 | Circle | On | 466 | 473
2 | Zigzag | On | 463 | 471
3 | Pressure and tilt in place | On | 62 | 26
5 | Circle | Off | 917 | 1,647
6 | Zigzag | Off | 930 | 1,758
7 | Circle | Off | 935 | 1,636
8 | Zigzag | Off | 942 | 1,688

Movement metric | Art Pen | Pro Pen 3
---|---:|---:
Merging on, rounds 1–2 (16 s) | 58.06/s | 59.00/s
Merging off, rounds 5–8 (32 s) | 116.38/s | 210.28/s
Peak one-second bin, merging off | 120 | 232
Mean arrivals per display callback, merging off | 1.94 | 3.50

The first unmerged pair yielded 115.44 vs 212.81 events/s. The second yielded 117.31 vs 207.75. Both pairs show the same direction. The Pro Pen 3 log preserves the first three accepted rounds byte for byte, then records the restart to add the eraser skip. The restart coincided with the change in merging. This is one participant and one run per pen, with similar gestures rather than identical physical inputs. Input Monitoring was unavailable, so these are app delivery rates. Neither raw device report rate nor Pro Pen 2 performance was measured.

## What the app should keep

All 4,715 Art Pen and 7,699 Pro Pen 3 events in the common windows were tablet-subtype drags with distinct timestamps within each round. Both runs had zero late callbacks in the 3,360 common intervals per pen. In round 6, with Stage 0’s layer settings, 458 of 480 callbacks had two Art Pen arrivals, while 386 had four Pro Pen 3 arrivals. Process every reading before drawing the next frame. A fixed two-reading buffer would lose data.

More readings did not translate into a comparable latency reduction. Median event timestamp to app arrival was 10.55 ms for the Art Pen and 10.46 ms for the Pro Pen 3 across the seven shared exercises. Round 6 median latest arrival to presentation was 32.34 and 32.20 ms respectively. This measures the newest visible dot, not every arrival or physical scanout.

Both pens showed changing pressure and tilt. The smallest observed pressure step was about 1/255 for both. The Art Pen returned 330 distinct rotation values across the common exercises. The Pro Pen 3 returned zero throughout. This was not a controlled barrel rotation test. Preserve the model and axis provenance when evaluating capabilities.
