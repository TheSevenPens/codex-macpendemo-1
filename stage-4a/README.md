# Tabs on macOS

Run `./mac tabs` or build `.build/Tabs.app` with `./mac tabs-bundle`. Use Command-N or + for a new document. Open image accepts PNG, JPEG and WebP. Drop on the canvas for a reference document or on Layers to import. The shared foreground color and clipboard travel between tabs. Paste creates a new layer and enters Transform. Pixels outside the destination can be moved back before Apply. Cancel leaves the initially pasted layer clipped at the canvas edge.

Command-W closes one tab. The front tab is replaced by the one to its right when possible. A saved position is identified by a unique token for each history step. Painting after undo creates a new token even at the same depth. Memory estimates include tile payloads, history and one canvas cache reservation per document. The shared budget is 1 GiB with up to 512 MiB of history, trimmed from background tabs first. Temporary encoding buffers and Swift object overhead are extra.

Tabs is the 4A configuration and supports flat PNG export. Use Documents for editable files.
