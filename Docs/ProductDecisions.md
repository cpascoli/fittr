# Product decisions

Minor ambiguities from `specs.md` were resolved as follows.

- **Bundle ID:** `dev.carlo.Fittr`
- **Weight increment default:** 2.0 kg, editable in Settings
- **Unilateral volume:** entered weight is load per hand; volume = weight × (left reps + right reps)
- **Usual workout time:** unset until onboarding; Calendar events then use noon if still unset
- **Estimated 1RM:** Epley `weight × (1 + reps / 30)` for 1–12 reps only, labeled as an estimate
- **Starting loads:** first session uses per-exercise defaults (goblet 12 kg, RDL 10 kg/hand, chest 8 kg/hand, row 10 kg/arm, shoulder 6 kg/hand, pulldown 25 kg, plank 30 sec). After that, last session and accepted progression win.
- **Progression at the heaviest dumbbell:** with Settings → Heaviest dumbbell set, a dumbbell lift never gets a heavier suggestion than that. Once it's there and every set reaches the top of the range, the summary offers one more set (up to 3), then a rep ceiling of 15, then nothing. Accepting writes the change to the template; heavier loads stay one-off planned loads.
- **Health / Calendar / Music:** requested only when the user enables the related setting
- **Exercise music:** local Music library only (playlists + title/artist search). Persistent IDs via MediaPlayer, not Apple Music catalog IDs.
- **Calendar:** write-only EventKit access by default
- **Demo history:** never seeded in production
- **Personal Team install:** use `Fittr/Fittr-PersonalTeam.entitlements` if HealthKit signing fails on a free Apple ID
- **Calorie estimates:** each food entry's photo and description go to the Claude API (`claude-opus-5-5`, structured output, server-side refusal fallback) only when an API key is saved in Settings. The key lives in the Keychain. A figure typed by hand is never overwritten; editing what was eaten drops the old estimate and asks again.
- **Energy balance:** burn = resting + Apple Health active energy + Fittr-logged strength, cardio and swim sessions (energy above resting, sessions capped at 2 hours) + 10% of intake for digestion. Recovery sessions and anything imported from Health add nothing, because their steps are already in Health's figure. Resting burn starts at 1,750 kcal at 91 kg (estimated from October to December 2026 weigh-ins) and moves 10 kcal per kilo. For today, resting is counted for the whole day so "left to eat" is meaningful from the morning.
- **Incomplete days:** a day with no food logged, or with any entry lacking calories, is left out of averages.
