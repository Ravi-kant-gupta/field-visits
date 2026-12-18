# Field Visits

A small Flutter app for a field agent who visits shops all day and often has no signal.
Log a visit, see today's visits, and see for each one whether it has reached the server.
Nothing is lost when the network drops: every visit is saved on the phone first, and
uploads are retried until the server confirms them.

**Demo:** [docs/demo.mp4](docs/demo.mp4) (24 s, iPhone simulator). Signal drops, two
visits are logged, the app restarts (the black blink about 15 s in) and the visits are
still there, signal comes back and both sync on their own.

<img src="docs/offline.png" width="260" alt="Two visits saved with no signal, marked Not synced"> <img src="docs/synced.png" width="260" alt="The same two visits after the signal returns, marked Synced">

## Run it

You need Flutter **3.47 or newer** (built and tested with Flutter 3.50.2 / Dart 3.14.2),
because Material now ships as the separate `material_ui` package. Start an Android
emulator or iOS simulator, then:

```sh
flutter run
```

That's the one command. It fetches packages too. To run the tests:

```sh
flutter test                                       # unit + widget tests, no device needed
flutter test integration_test -d <device id>       # the whole offline story on a simulator
```

### Try the offline path

Tap the **signal icon** at the top right of the list. It opens a panel with:

- **Simulate no signal**: every upload fails, as if the phone had no network. Switch it
  off and everything that was waiting syncs straight away.
- **Server failure rate** (starts at 30%): how often the fake server fails while you are
  online. Half of those failures are a plain 503. In the other half the server stores the
  visit but the reply is lost, which is the case that causes duplicates if the client
  isn't careful.
- How many visits the server holds, and how many re-sent duplicates it ignored.

## How it works

```
LogVisitScreen ──▶ VisitsController ──▶ VisitRepository (SQLite) ◀── SyncService ──▶ VisitApi
TodayScreen   ◀──        (reloads on every sync status change)                     (FakeVisitApi)
```

- **The phone is the source of truth.** A visit is written to SQLite before anything
  else happens. Sync only ever changes a visit's status, never whether it exists.
- **Every visit has a sync status:** `pending` (saved, not sent yet), `syncing`,
  `synced`, or `failed` (with the error and the time of the next try). The list shows
  it on each card, and a banner shows how many are still waiting, including any from
  earlier days.
- **Retry with backoff.** A failed upload is retried after 2 s, 4 s, 8 s and so on, capped
  at 5 minutes. It never gives up, because giving up would mean losing a visit silently.
  One visit failing does not block the others.
- **A sync runs** after each save, when a backoff timer fires, when the network comes
  back, when the app comes back to the foreground, and on pull-to-refresh. The last three
  skip the backoff wait. Only one sync runs at a time. A request that arrives during a
  sync queues one more pass instead of starting a second sync in parallel.
- **No duplicates.** The visit id is a UUID made on the phone and doubles as an
  idempotency key, so the server can recognise a re-sent visit. This covers the "server
  got it but the reply was lost" case.
- **Crash during upload.** A visit left in `syncing` when the app was killed is put back
  in the queue on the next start.
- **Photos (stretch).** The picker's temp file is copied into the app's documents folder,
  and the visit stores only the file name, because the absolute path can change between
  installs on iOS.

```
lib/
  main.dart                 wiring
  visits_controller.dart    what the screens talk to
  models/visit.dart         Visit, outcome, sync status
  data/                     SQLite repository, photo store
  sync/                     SyncService (queue + backoff), VisitApi, fake server, network monitor
  ui/                       today list, log form, sync badge
test/                       sync/retry, SQLite and widget tests
integration_test/           the offline story, end to end on a device
```

## Tests

- `test/sync_service_test.dart` covers the sync and retry logic: success, failure and
  backoff, no retry before the backoff is up, forced retry, backoff doubling and its cap,
  a lost response retried without a duplicate, one bad visit not blocking the rest,
  recovery from a crash mid-upload, overlapping sync calls, and the retry timer firing
  on its own (using `fake_async`).
- `test/visit_repository_test.dart` runs real SQLite through `sqflite_common_ffi`. Visits
  survive closing and reopening the database, the "today" query respects day boundaries,
  and unsynced visits from earlier days are still found.
- `test/widget_test.dart` checks that the form rejects empty input, that a saved visit
  shows up with a "Not synced" status, and that pull-to-refresh then syncs it.
- `integration_test/offline_sync_test.dart` runs the real app on a simulator. It turns
  the signal off and logs two visits. It then restarts the app inside the test: it closes
  the database, takes the whole app down, and starts it again from the same database
  file. Both visits are still there. Finally it turns the signal back on and waits until
  both are synced. The demo video is a recording of this test.

## Checked

- `flutter analyze`: no issues.
- `flutter test`: 14 tests pass.
- The integration test passes on an iPhone 17 simulator, twice in a row.
- `flutter build apk --debug` builds. I did not run it on an Android emulator.
- I found and fixed one bug along the way. The iOS camera and photo-library permission
  strings were missing, so tapping **Camera** or **Gallery** on an iPhone would crash
  the app.

## Known limits

- The fake server lives in memory inside the app. It forgets everything on restart, so
  its counters restart from zero.
- Only a `hasPhoto` flag is sent, not the photo itself.
- Sync only runs while the app is open.
- Visits can't be edited or deleted.
- If the app is left open past midnight, the "today" list only rolls over when the app
  comes back to the foreground.

## What I'd do next

1. **Background sync.** Use WorkManager on Android and BGTaskScheduler on iOS, so a visit
   logged offline still goes up after the phone goes back in a pocket. Today it waits
   until the app is opened again.
2. **A real endpoint.** `POST /visits`, with the visit id sent as an `Idempotency-Key`
   header, behind the existing `VisitApi` interface. Nothing else in the app has to
   change.
3. **Upload photos separately.** Each photo gets its own queue and retry state, so a slow
   upload over a poor connection doesn't hold up the small visit record.
4. **Treat "connected" as a hint.** `connectivity_plus` reports a network link, not
   working internet. On a captive Wi-Fi, for example, the app thinks it's online. That
   doesn't lose data, because uploads just fail and back off, but a cheap reachability
   check would give a more honest status.

## One thing I'd change

I'd move the sync state off the visit row into a separate **outbox** table, with one row
per change to send. Keeping the status on the visit works while visits can only be
created. Once they can be edited or deleted, an edit made after the first upload needs
its own entry in the queue, and a per-visit status can't represent that. An outbox also
gives photo uploads somewhere natural to live.
