# Record sleeve launch

`generate.py` writes `Caffy/Resources/RecordSleeveLaunch.json`, the Lottie animation on the launch screen (`CaffyLaunch.swift`): the record slides out of the teal sleeve, spins once as the sleeve's dashed circle draws on, and settles as in the app icon. Edit the art or timings in the script, then regenerate:

    python3 tools/record-sleeve/generate.py

The art uses the icon's own 1024 × 1024 coordinates. If you change the length (`END`), update the timings at the top of `CaffyRecordLaunch` to match.
