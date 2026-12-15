# Foundation checks

Run ./run-checks.sh. A temporary Swift Testing Issue.record("sentinel") produced status 1, then was removed. The window adapter test initially failed on flipped Y, fixed by scaling the view-local offset. Status 0 after both changes.

* Headless Swift Testing verifies all 90 pressures, timestamp order, two transforms, optional twist and complete rollback after 45 samples including proof of pixel changes.
* Release --selftest constructs a local untrusted NSEvent and passes it through mouseDown. The result matches replay. It compares the Metal backing image with an all-tile rebuild after ten strokes at each of fit, exact and mirrored rotation. Maximum 64-pixel tiles per partial batch were 119, 41 and 131 of 2961. The test reads the image before the final drawable blit. It cannot validate WindowServer or panel output.
* Five negative controls failed as intended. Zero and double commits reported their actual counts. Two 40 ms stalls inside work registered as app, two outside as below the app. Resigning key status mid-stroke invalidated focus and cancelled the stroke.

The first gate checkpoint has 13 invalid Wacom trials. Closing the calibration window left fresh trial windows without focus. Activation now occurs before each trial and the fault harness checks key status. Contact counting excludes unrelated mouse hover. The [complete gate](PERFORMANCE.md) kept all 70 trials. Run `DEVELOPER_DIR=/Library/Developer/CommandLineTools python3 verify.py` for an independent consistency check, or substitute report.py for Markdown. The 2× Dell failed the sustained test. See its raw file for both invalid focus proofs and the single late callback. No post-failure selection or raised limit.
