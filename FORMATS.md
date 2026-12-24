# File formats

The app keeps its data in a private repository, in a folder called `app/`. Nothing in that folder is public. The examples here are made up.

| File | Written by | What it is |
|---|---|---|
| `app/settings.json` | a person | Starting weights and personal rules. The app only reads it |
| `app/workouts/2030-01-07-B-1a2b3c4d.json` | the app | One finished workout. Rewritten if a set or note is corrected. GitHub lists at most 1,000 files per folder, which matters only when a new phone brings back the history |
| `app/changes.json` | the app | Weights set by hand between workouts, reports of back pain, and machine weights learned in deleted workouts |
| `app/rules-start.json` | the app | Only after the program changes, or when settings arrive after the first workouts: where every exercise stood just before. New rules go on from there and never judge older workouts again |
| `app/rules-now.json` | the app | Where every exercise stands now. A new phone with a newer app starts from it |

Slots and exercises use the names in `Program.swift`, such as `benchB`, `legCurl` and `beltSquat`. Weights are in pounds. For chin-ups and hip extensions they are what is added to the body. Times are local, with their offset.

## settings.json

```json
{
  "format": 1,
  "startingWeights": {
    "squat": 225,
    "squat.beltSquat": 100,
    "benchB": 185,
    "row": 110
  },
  "machineWeights": { "row": [100, 110, 125] },
  "gentleStarts": { "facePull": { "workouts": 2, "sets": 1, "repsLeft": 4 } },
  "repeatedPain": { "crunch": "drop", "legExtension": { "restartAt": 35 } }
}
```

- **startingWeights:** by slot. Add `.exercise` for a replacement, which has its own weight in each slot. Anything left out starts with "find a weight".
- **machineWeights:** weights known to exist, with nothing in between them. Lighter and heavier ones are guessed until the app learns them.
- **gentleStarts:** fewer sets and more reps left for the first few workouts.
- **repeatedPain:** `"drop"` stops the exercise the second time it hurts. `restartAt` goes back to that weight, and uses the replacement if it hurts twice in a row.

The app reads it whenever it connects until the first workout is saved, and then leaves it alone. A mistake in it is shown in the app and nothing is loaded.

## A workout

- `exercises` is in program order. `order` on each set gives the order they were really done in.
- `planned` is what the app recommended before the workout, and why. No `weight` means it had to be found.
- `repsLeft`: 4 means 4 or more. A missing `start` means the set was logged without tapping Start.
- `skipped` gives the reason. `bonus` marks optional sets.
- `pain`: where, what was done about it (`wentLighter`, `shorterRange`, `switched` or `stopped`, or `afterwards` if it was reported when the exercise was already over) and the weight and the number of the set that hurt. `lighterWeight` says whether a lighter one felt fine.
- `changedWeight`: another weight than planned was used. `nextTime` is `backToPlan`, `keep` or `notAvailable`.
- `nextWeights`: what a machine's next weight turned out to be.
- `skipFourthSetsSince`: only if that question was answered on a later day.
- `rulesUse`: the original values of a workout corrected after something newer had already changed the weight. The rules keep using these.
- `endedEarly` gives the reason. `endedByItself` means nobody tapped Finish.
- Heart rate is never saved here. It stays in Apple Health.

## Changing the program or the rules later

After every workout the app saves a checkpoint of where each exercise stands: weight, counts, comebacks, breaks and known machine weights. When a new version of the app has another `Program.version` or `Program.logicVersion`, it goes on from the last checkpoint. So nobody's old workouts are judged again.

- **Raise `Program.logicVersion`** with any change to how workouts are judged, even a bug fix. `LogicVersionTests` fails until you do.
- **Raise `Program.version`** with any change to `PROGRAM.md`.
- An exercise whose sets, rep range or reps to leave changed restarts its counts, and keeps its weight, pain history and known machine weights.
- A new exercise starts with "find a weight".
- **Never delete an exercise or slot from the code,** even when the program drops it, because old files and checkpoints name it. Take it out of `Program.slots` only.
- A workout that still has open questions, or that ended by itself, isn't settled. The checkpoint is taken before the first of those, so answers and late sets still count. The few workouts since then are judged by the new rules.
- After a change, correcting a workout from before it no longer changes a weight.

`rules-now.json` and `rules-start.json` hold `program`, `logic`, `targets` (each line's sets and reps then), `through` (everything up to that time is included) and `coach` (the state itself, which only the app reads).
