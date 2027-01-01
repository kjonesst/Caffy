# Caffy handover

Written 1 January 2027, at commit `e4b4feb` on `modelling`.

The [README](README.md) explains what Caffy does, its rules and its known constraints. [MusicKit findings](docs/notes/musickit-findings.md) records what has been proven on a real iPhone. This file covers where the work stands, what's unfinished, and what would trip up someone new.

This repo is public, so keep song titles, places, photos and anything else personal out of this file too.

## Where things stand

- **Branch:** work happens on `modelling`. The working tree was clean when this was written.
- **Not on GitHub yet:** the last three commits (`63af105`, `03c1121`, `e4b4feb`).
- **Pull request:** [kjonesst/Caffy#17](https://github.com/kjonesst/Caffy/pull/17) (`modelling` into `main`) is open. It doesn't include those three commits until they're pushed. Its title covers only part of what's in it, and its description is empty.
- **Licence:** `main` on GitHub now has GPL v3, while `modelling` still has the old MIT file. Merging the pull request should keep GPL v3. That file is the only thing `main` has that `modelling` doesn't.
- **Tests:** the full suite passes at this commit: 917 tests ran and 11 were skipped. Nine of those need a real iPhone or the network, one needs real file protection, and one only saves a new test database. `TempHomeTimingTests` was left out (see Clean-up).
- **On an iPhone:** an earlier build of the new era rules has run on one. The home-distance fix, the years in titles and the ruler and river changes have no recorded iPhone check yet. See the checks below.

## What changed recently

| Commit | What it did |
|---|---|
| `e4b4feb` | Titles that are only two months now include the year, in saved eras too |
| `03c1121` | New era rules: everyday places, which trips count, outings, and titles that only name places the card shows. Anything within 25 km of home's centre is now home |
| `63af105` | Library's month ruler is drawn in short sections, and the genre river rests when it's covered or scrolling |
| `b292cd9`, `e09aab8` | Hint arrow on the era sheet |
| `8dd4682` | Swatch card that explains the genre river |
| `299d34c`, `2f6c4f9` | Each era's card songs and photos are saved during a sync, so Home doesn't work them out at launch |
| `4114063` | Fixed a crash when a sync deleted eras while the profile or Library was reading them |
| `11075cd` | Notifications are planned in the background, and repeated playlist and cover checks are skipped |

## To do next

### 1. Check on an iPhone
- [ ] **Era rules and titles:** after the first sync with the new build, check that suburbs near home no longer become trips, and that two-month titles have a year. Finished eras keep their old boundaries, so only newer ones are regrouped.
- [ ] **Renamed playlists:** tap Listen on one published era whose title changed. Check that the same playlist is renamed, and that another tap still updates it. Whether a playlist's ID survives a rename is still an open question.
- [ ] **Month ruler:** flick quickly through Library. There should be no gaps.
- [ ] **River:** stop a scroll suddenly, then open and close the profile. The river should carry on without a jump.
- [ ] **Notifications and background recording:** neither has been confirmed on a device.
- [ ] **Live tests:** run `LiveAdapterTests` with `CAFFY_LIVE_ADAPTERS=1`. The instructions are at the top of [LiveAdapterTests.swift](CaffyTests/Eras/LiveAdapterTests.swift).

### 2. Decide what the listening report means
This is the project's main validation point (README, Roadmap step 3). After 42 days of recording, the coverage report of 1 January 2027 says **borderline**: 35% of moments since recording began have a song Caffy saw played near them. The pass mark is 40%.

- The README's plan for a borderline result is to try background recording first. It's built, but not confirmed on a device, so that check comes first.
- The pass mark also needs 7 of 10 spot-checked matches to be right. There's no record of that being done.
- The README still says the report is "still to come".

### 3. Clean up
- [ ] Remove the temporary timing test, which was only for measuring:

  ```bash
  git rm CaffyTests/TempHomeTimingTests.swift
  ```

- [ ] Decide whether to keep the `perf/home-scroll` branch and its worktree. It holds scroll-measuring switches (`PerfFlags`) for the old Home screen and is about 90 commits behind. Its iPhone results were never collected.

## Known issues

- **Playlist creation can fail on Apple's side.** In December 2026 every new playlist failed for a while with `ICCloudClientErrorDomain` code 2018, even one with 5 songs that had worked before. The Music app was also slow to add songs at the time, and it cleared up without a fix in Caffy. Apple doesn't document the code.
  - Caffy says "Couldn't reach Apple Music", which is misleading here. Debug builds show the real error under the listen button.
  - Suggested but not built: retry once or twice, then say that Apple Music is still syncing.
- **Harmless console messages.** `ICUserIdentity … Client is not entitled to access account store` and `cloudLibraryEnabled=NO` come from Apple's frameworks. They weren't the cause of the playlist failures above.
- **Database errors in the test log are expected.** Some tests open a damaged database on purpose.
- **The genre river's widths are sample data** until there's a source for older listening history.

## Performance

Measured in the simulator with 60 made-up eras, so an iPhone's numbers will differ. Graphics work couldn't be measured there.

- **Library:** scrolling uses about 18% of a processor core, down from about 30% before `63af105`.
- **Home is the heaviest screen**, with about 6,000 layers against Library's 700, partly from the Liquid Glass on every card ([EraCard.swift](Caffy/Views/Home/EraCard.swift)). Changing it could change the look, so it needs before-and-after options first. The owner has said not now.
- **Opening Library for the first time** pauses for about 150–260 ms while every print is built.
- The era rules in `03c1121` are newer than these measurements, so their effect on sync time isn't included.

### Keep these in place
- **Use the saved card data.** Home should read `Era.cardList`, `collagePhotos` and `songCount`. Calling `era.songs` or `era.moments` in a view builds the whole playlist or loads every moment.
- **Don't draw one very tall `Canvas` in a scroll view.** SwiftUI redraws all of it again and again. See [RiverRuler.swift](Caffy/Views/Library/RiverRuler.swift).
- **Pause animations nobody can see.** The river, shimmer and button outline all stop when they're off screen or covered. A new full-screen cover over Library should pause the river too, as [ProfilePresenter.swift](Caffy/Views/Shell/ProfilePresenter.swift) does.
- **Syncs stop early when nothing has changed** ([SyncRecord.swift](Caffy/Eras/Adapters/SyncRecord.swift)). A new input to the eras must be part of that record, or its changes will be missed.

## Decisions to respect

- **The owner makes every commit.** AI assistants leave changes uncommitted for review, and may suggest a message.
- **Don't split Library's genre river into segments**, and **don't put a time limit on the `MemoryBurst` animation**. Both were ruled out because they change how the screens feel. (The ruler beside the river is split, but the river isn't.)
- **Show before-and-after options** for any performance change that affects the look.

## Finding your way around

| Folder | What's there |
|---|---|
| `Caffy/Eras` | How eras are made: grouping, home and trips, titles, colours. Mostly pure functions. Every threshold is in [EraBuildConfig.swift](Caffy/Eras/EraBuildConfig.swift) |
| `Caffy/Eras/Adapters` | The sync ([LibrarySync.swift](Caffy/Eras/Adapters/LibrarySync.swift)), saving, and Apple Maps, Vision and photo colours |
| `Caffy/Music` | Recording plays, publishing playlists, cover art and the iCloud backup |
| `Caffy/Models` | The saved data (SwiftData) |
| `Caffy/Notifications` | What to announce, and when |
| `Caffy/Views` | Screens: Home, Library, Profile, Onboarding, Launch |
| `docs/notes` | Device findings, and the [feature checklist](docs/notes/habit-loop-checklist.md) with ideas not built yet |

One sync reads the photos, groups them into moments, records new plays, builds the eras and saves them. Place names and cover art need the network, so they're filled in afterwards.

**Two things to know before changing code:**
- **Eras freeze 14 days after they end.** They're never regrouped, so a new rule only reaches newer eras. Renaming frozen eras needs its own one-time step.
- **New saved properties must be optional.** Otherwise an existing database may not open. See the note on `colors` in [Era.swift](Caffy/Models/Era.swift).

## Building and testing

- Written with Xcode 27.3. The app needs iOS 27.
- The simulator has no Apple Music, so Home and Library stay locked. Launch with `-fakePermissions allGranted` to unlock them. The README's Design section lists the other launch options.
- Run the full suite from the repo folder:

  ```bash
  xcodebuild test -project Caffy.xcodeproj -scheme Caffy -destination 'platform=iOS Simulator,name=iPhone 17' -parallel-testing-enabled NO
  ```

- If `xcodebuild` says it needs Xcode, put `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in front of it.
- The tests take about 40 seconds once built.
