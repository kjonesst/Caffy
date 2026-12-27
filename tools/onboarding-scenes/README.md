# Onboarding scenes

`generate.mjs` writes `Caffy/Assets.xcassets/Onboarding`: the landing page's drawings, cut into layers the app moves (`Caffy/Views/Onboarding/Scenes`), each with a night version for dark mode. It needs the `Caffy-landing` repo next to this one, with its packages installed, and only reads from it:

    node tools/onboarding-scenes/generate.mjs

Pass a path if the repo is somewhere else. It empties the `Onboarding` folder first, so don't keep anything else there.

- The day and night colours are at the top of the script. The skies and walls behind the drawings are in `SceneColors` in the app.
- At night the sunset's sun is a moon, and the birds have no night version because the app draws stars instead. The moon's colours are repeated in `NightSky`, for the button's little moon.
- Each layer's box is in the drawing's own units and is repeated in the Swift scenes. If you change one, change both.
- `PEOPLE` lists who is exported from the landing page's crowd, by number. `ScenePerson` names them in the app.
