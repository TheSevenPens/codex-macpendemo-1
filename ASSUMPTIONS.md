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
