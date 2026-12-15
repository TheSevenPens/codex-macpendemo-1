# Porting notes

Page | Guide wording | Mac choice | Suggested wording
---|---|---|---
Using with an AI agent | Have Chrome installed | Installed CLT Swift 6.4 | Check the target toolchain before building
Mac track | Accessibility | check actual SwiftPM process trust | Record host and child preflights separately
Display | device pixels | backing dimensions can differ from panel | Record backing and native resolution independently
Specs overview | index.html | LAUNCHER.md and ./mac stage | Give one launch entry and status per stage
Specs overview | GitHub Pages | local executable | Exercise supported launch locations
Using with an AI agent | Node.js | SwiftPM native engine with CLT framework search path | Verify compiler and test runtime independently
Stage 0 | window.shell | Canvas.send | Define an event ingress and work reporter
Stage 0 | dataset.ready | key window and display callback | Specify readiness observable by the runner
Layer 0 | pointerType | tablet mouse subtype plus tabletPoint | Identify tool and carrier separately
Layer 0 | twist | optional, absent until capability established | Separate measured zero from unsupported
Layer 4 | arrived | relative seconds on monotonic clock | Give units at each boundary
Layer 3 | getBoundingClientRect | convert from window then multiply local coordinates by backing scale | Name input origin, orientation and scale
View | CSS pixels | flipped AppKit points | Express view in backing pixels
Testing with real input | Input.dispatchMouseEvent | local NSEvent adapter test plus separate physical session | Report injection boundary and trust
Implementation order | trusted or injected | direct replay is deterministic only | Treat device coverage separately
Tile sizes | 256 × 256 | one private texture with 64-pixel subregion uploads | Choose cache granularity independently of dirty units
Performance | requestAnimationFrame | NSView display link in common run loop modes | Measure callback entry on a monotonic clock
Benchmark | JS heap | process peak RSS in bytes | Specify peak versus current and units
Benchmark | TopLevel.RequestAnimationFrame | CACurrentMediaTime for callbacks and work | State which clock each timestamp uses
Benchmark | pointercancel | resign key, proximity exit or Escape | Define explicit lifecycle and cancellation signals
Stage 0 | every brush | two colours of the same round stamp for switch, one algorithm at maximum | Separate presets from distinct brush engines
Stage 0 | redraws only that part | dirty compute regions and a final whole image blit | State whether presentation copies count
Specs overview | --force-device-scale-factor | fixed NSScreen backing scale | Record real scale and mark an unmet minimum
Specs overview | Page.captureScreenshot | read persistent Metal image with getBytes | Name the last component verified
Specs overview | temporary folder | explicit runtime fault switches in selftest | Require an independent failure for each mutation
Stage 0 | /stage-0/ | SwiftPM executable from repository root | Give working directory and asset root
Stage 0 | bench.mjs | compiled runner in Stage | Publish fixtures and schema independently
Benchmark | element under the point | NSView tracking and mouse drag delivery | Describe capture semantics per phase
Benchmark | Deactivated | key status on every trial window | Prove a normal trial keeps focus before testing loss
Benchmark | browser | display link on the view | Give the clock, screen and callback source
Benchmark | afterSwitch | use two color presets | Define single-brush behavior explicitly
Benchmark | 150 ms | first callback work after lift | Also report synchronous work before callback separately in a future schema
Windows frames | WriteableBitmap | blit subregions of one persistent texture | Measure bytes at the actual upload boundary
Windows frames | resource cache | explicit texture lifetimes | Report cache policy or allocated surfaces
Windows frames | ANGLE | native Metal | Record backend, driver visibility and unified memory
Testing with real input | injected input | permission-gated process-local CGEvent and separate direct replay | State when a skipped system test leaves an evidence gap
Stage 0 | Cancel | Escape via cancelOperation and loss of key status | Specify the action and give platform key equivalents separately

## Where Mac experience affected the design

I chose a view-local display link in common run loop modes so dragging continues to drive frames. A persistent backing image makes incremental shading independent of which drawable arrives next. The guide should name both requirements. I also chose a private document texture and ordered staging blits to avoid a CPU write racing an earlier draw. The serialized transfer winner alone cannot settle that choice. The guide should require a measurement with a sampling consumer and a separate measurement of CPU submission.

I used the existing Command Line Tools with a per-process environment, SwiftPM's native build engine, and explicit Swift Testing framework paths. Those are launcher details for this installation. The portable guide should ask for a build, a failing test and a visible key window before work begins. The Mac page should include the exact commands and a warning that an agent's workspace permissions do not determine macOS privacy preflights.

## What changed after physical use

Page or brief | Assumption | Observed problem | Portable revision
---|---|---|---
Mac probe, “single command” | The participant should launch the test | Terminal work interrupted drawing | The operator launches a ready screen and verifies the mapped display
Mac probe, “on each display” | Moving the window moves the pen | The Dell is outside the Cintiq mapping | Separate display-only workloads from physical input targets
Mac probe, original implementation | Window chrome can carry instructions | The participant missed timed prompts | Put the action and remaining time inside the participant’s field of view
Mac probe, “fast zigzags” | A fixed traversal time suits any display | One second across a 24-inch display was too fast | Calibrate physical reach and speed, and log the protocol version
Mac probe, original implementation | An initial wait implies readiness | A person needs a predictable movement cue | Use contact, a visible countdown and an explicit scoring boundary in guided tests

I initially treated the window title as an adequate prompt and assumed the second display was reachable. Both choices failed in use. The final [participant protocol](probe/GUIDED-SESSION.md) belongs in the shared guide. The AppKit and Metal code belongs in the Mac implementation.
