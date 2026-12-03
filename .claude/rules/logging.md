---
paths:
  - "packages/**/*.dart"
---

# Logging

A log statement explains what is happening right now. Read in order, the log of a run is the story of what the code did, and each statement also documents the block of code around it.

- **Density:** roughly one log statement per ten lines of code that does real work. A complex block gets them along the way, not just at its start and end. Small, obvious functions (getters, mappers, one-liners) get none.
- **Domain changes always log:** creating, changing, archiving, restoring, deleting, starting and stopping tracking, migrations, anything that changes what the user would see as their data. Say what changed, by ID and count.
- **Say what is happening:** one event per line in plain words (`event=entry_split`, not `event=here` or `event=done`), with the fields that make it understandable, such as IDs, counts, durations and outcomes.
- **Never log free text the user wrote:** no notes, descriptions or project names. Log IDs instead. The same goes for tokens and anything else secret.
- **Levels:** `debug` for detail that helps while developing, `info` for what happened to the data, `warn` for something that was refused or recovered, `error` for something that failed.
- **Log where it happens:** any code may log, in every package. Call the logger at the spot where the thing happens; don't hand a callback to the caller so that it can log for you.
- **No `print`:** log through the logger. Every package logs through the `LogbookLog` port that is passed in, so `logbook_core` stays free of packages and `dart:io`. The app implements the port on `package:logging`, which brings the levels, the filtering and the time of each event; only the logfmt lines and the rotating file are our own.
