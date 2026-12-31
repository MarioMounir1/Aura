# Sending a fix to Aura users

There are two tools. Use the first one that solves the problem.

| Problem | Use | How long |
| --- | --- | --- |
| The coach, ads or the trial offer is broken | [A switch on the server](#1-switch-something-off) | A few minutes |
| Anything else in the app's own code | [A fix over the air](#2-send-a-fix) | About an hour with testing |
| Icons, permissions, plugins, the Flutter version, Android files | A new Google Play build | Google's review time |

> **Status (30 December 2026):** the switches work once the server is deployed.
> Aura is connected to Shorebird, but users cannot get fixes until one Play build
> made with Shorebird is out ([how](#every-new-play-build-from-now-on)).
>
> **Tried on an emulator** with a test version (`0.0.1+1`): sending a changed word
> to "test", seeing it after reopening, a phone not on "test" not getting it, and
> the undo. **Not tried yet:** sending to 10%, sending to everyone, and a fix that
> crashes.

## 1. Switch something off

On Render, open the Aura server, then **Environment**. Add one of these and save
so that the server restarts:

| Name | Value | What happens |
| --- | --- | --- |
| `SWITCH_COACH` | `off` | The coach chat and the daily coach card disappear, and the payment screen no longer lists the coach. The server refuses coach requests, also from old app versions. Plans and workouts keep working. |
| `SWITCH_ADS` | `off` | No ads are loaded or shown. |
| `SWITCH_TRIAL` | `off` | The payment screen stops offering a free trial, and Google Play sells the plan without one. |

**Undo:** delete the line, or set it to `on`, and save again.

**Check it:** open `<server address>/api/v1/app-switches`. It should say `false`
for what you switched off.

Phones ask when the app opens or comes back to the front, at most every 5
minutes. If a phone cannot reach the server, it uses safe values: no ads, no
trial offer, coach visible.

Good to know:

- App versions from before the switches ignore `SWITCH_ADS` and `SWITCH_TRIAL`.
- On iPhone the App Store decides about the trial, so `SWITCH_TRIAL` does nothing
  there. End the trial offer in App Store Connect instead.

## 2. Send a fix

Run every `shorebird` command in the `mobile` folder.

In the examples the version in the store is `1.2.1+111` and the fix is number
`1`. Use your own numbers. `shorebird patch` prints the fix number, and Google
Play Console shows the version.

### Step 1: make the fix

Start from the exact code of the version users have, not from newer work:

```bash
git switch -c hotfix/short-name release-1.2.1+111
```

Fix the bug, then run the tests. All must pass:

```bash
flutter test
```

Commit the fix. Bring it into `main` as well, or the next Play build will have
the bug again.

### Step 2: send it to "test" (your phone only)

```bash
shorebird patch android --track=test --release-version=1.2.1+111
```

**If Shorebird warns that native code or assets changed, stop.** That fix needs a
new Play build. Do not force it.

### Step 3: try it on your phone

Only once per phone: open Aura, go to **Me**, scroll to the bottom, hold down the
small word **Aura**, then tap **Get them**.

1. Open Aura and wait about a minute.
2. Tap the small line at the bottom of **Me**. It says "close and reopen to
   finish updating".
3. Close Aura completely (swipe it away) and open it again.
4. The line now says `Aura · update 1 · test updates`.
5. Check the fix. Then log a meal, start a workout and open the payment screen.

### Step 4: send it to 10% of users

```bash
shorebird patches promote --release-version 1.2.1+111 --patch-number 1 --rollout 10
```

This moves the fix from "test" to "live". Shorebird calls live `stable`.

Without `--rollout 10` it goes to **everyone at once**.

Wait a day. In Firebase Crashlytics, look for new crashes in this version.

### Step 5: send it to everyone

```bash
shorebird patches rollout --release-version 1.2.1+111 --patch-number 1 --percentage 100
```

You can go to 50 first. The number can only go up. To stop, undo the fix.

## 3. Undo a fix

```bash
shorebird patches rollback --release-version 1.2.1+111 --patch-number 1
```

This works at every step: test, 10% or everyone. Phones hear about it the next
time they check, and go back to the previous working version the next time Aura
opens after that. So users may need to **open Aura twice**: in the test, the
first opening still showed the fix and the second did not.

If the problem is the coach, ads or the trial, switch it off first (section 1).
That is faster.

## What happens by itself

- **Downloads happen in the background.** A phone checks when Aura opens or comes
  back, at most once an hour. The fix is used the next time Aura starts. Aura
  never restarts itself, so workouts and scans are not interrupted.
- **A failed download changes nothing.** The phone keeps its version and tries
  again later.
- **A fix that cannot load is dropped.** Aura closes once, and the next time it
  opens the phone uses the last working version.
- **A fix only reaches the version it was made for.** Every fix belongs to one
  exact version, such as `1.2.1+111`. If users have two versions, send the fix
  once for each.

**What does not happen by itself:** if a fix loads but crashes later, phones do
*not* go back on their own. You must run the undo command. Aura checks for
updates before doing anything else at start, so the undo can reach those phones
too. This is why step 4 starts with 10%.

## One-time setup

**Done on 30 December 2026.** You only need this again on a new computer, and
then without steps 1, 5, 6 and 7: `shorebird.yaml` is already in the code, and
creating it again would make a second app that users do not have.

Fixes can only reach app versions built with Shorebird. The version in the store
today was not, so **one more normal Play build is needed**.

1. Create an account at <https://console.shorebird.dev> (Google or Microsoft
   sign-in). The free plan covers 5,000 installed fixes a month: one fix on one
   phone counts as one.
2. Install the Shorebird tool. Keep at least 10 GB free for it and the builds:

   ```bash
   curl --proto '=https' --tlsv1.2 -sSfL https://shorebird.dev/install.sh | bash
   ```

3. Open a new terminal and sign in:

   ```bash
   shorebird login
   ```

4. In Android Studio, open **Settings > Languages & Frameworks > Android SDK >
   SDK Tools** and install **Android SDK Command-line Tools (latest)**. Without
   it the build stops with "failed to strip debug symbols".
5. In the `mobile` folder, connect Aura. This creates `shorebird.yaml`:

   ```bash
   shorebird init
   ```

6. In `shorebird.yaml`, set `auto_update: false`. This is required. Otherwise
   Shorebird also checks by itself, and always for live fixes, so the test phone
   would not stay on test.
7. Commit `shorebird.yaml` and `pubspec.yaml`.

## Every new Play build from now on

1. **Deploy the server first**, then release the app. Without the new server, the
   app shows no ads and no trial offer.
   - Render does **not** change the database. If `backend/prisma/schema.prisma`
     changed since the last deploy, back up the live database and add the new
     tables and columns first. Otherwise logins can stop working.
   - With Auto-Deploy on, pushing to `main` puts the server live at once.
2. Raise the version in `pubspec.yaml`.
3. Build with Shorebird instead of `flutter build appbundle`:

   ```bash
   shorebird release android --flutter-version=3.50.1
   ```

   Always give the Flutter version. Without it Shorebird uses a newer one.

   It sends a copy to Shorebird. It does not send anything to Google Play.
4. Mark the exact code, which step 1 of every fix needs:

   ```bash
   git tag release-1.2.1+111
   ```

5. Upload the `.aab` file it made to Google Play as usual.

## If the server itself is the problem

Deploy the branch `rollback/old-server-new-columns`. Do not use Render's Rollback
button to go back to a deploy from before 31 December 2026: those miss security
fixes.
