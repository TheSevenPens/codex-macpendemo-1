# The benchmark's recorded strokes

**Version 1.** The fixed set of pen strokes [the benchmark](../benchmark.md) replays, the same on every platform. [benchmark.json](../benchmark.json) names which file each workload uses, and which of its strokes.

All five are in [Stroke Corpus's format](https://github.com/TheSevenPens/StrokeCorpus/blob/main/FORMAT.md), at full precision: one JSON file per recording, readings as rows named by `columns`.

| File | What it is | Where it came from |
| --- | --- | --- |
| `fast-stroke.json` | PF5's fast stroke: a long, slightly curved diagonal in 0.5 s, 90 readings in bursts of three, one burst every 1/60 s, ending with a zero-pressure lift | Synthetic, written by [make-synthetic.mjs](make-synthetic.mjs) |
| `figure-eight.json` | PF8's figure 8: traced twice in 4 s, 961 readings at 240 a second | Synthetic, written by [make-synthetic.mjs](make-synthetic.mjs) |
| `multi-stroke-intuosprolarge-2025-20261008-172050.json` | *Low pressure strokes*: twelve slow strokes at light pressure. The benchmark uses stroke 1 (5.2 s) | Stroke Corpus, Wacom PTK-870 |
| `multi-stroke-intuosprolarge-2025-20261008-172455.json` | *Four loops*: four hand-drawn loops, 1.5 to 1.8 s each | Stroke Corpus, Wacom PTK-870 |
| `multi-stroke-intuosprolarge-2025-20261008-171943.json` | *Smooth pressure change*: five strokes; the benchmark uses stroke 4 (6.7 s) | Stroke Corpus, Wacom PTK-870 |

**The real recordings are copied unchanged** from [Stroke Corpus](https://github.com/TheSevenPens/StrokeCorpus) at commit `80fc94d` (November 2026). Stroke Corpus is by TheSevenPens, under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/): credit Stroke Corpus and TheSevenPens wherever these files are used.

**The synthetic ones** are written in the same format, so the replay reads every recording one way. Their `gesture` is `synthetic`, and their `device` says they were generated, so no one takes them for a pen's readings. Their positions are in made-up units: the replay places every recording to fit the canvas, so units do not matter. Run `node make-synthetic.mjs` here to write them again; the bytes come out the same.

**Changing the set** makes a new version. Raise `recordingsVersion` in benchmark.json and the version above, and do not compare results across versions.
