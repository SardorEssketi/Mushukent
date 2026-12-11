# Android: automated Play upload (proposal only, not implemented)

Status: **proposal**. Today the owner builds the AAB (`docs/DEPLOYMENT_MANUAL.md`, "Canonical
production AAB build") and uploads it in Play Console by hand. Nothing below exists yet; it needs
the owner's decision before any work.

## What it would do

`scripts/release.ps1 android --aab <file> --track internal` would:

1. check the AAB: package name, version code higher than every track's, signed with the upload
   key (`bundletool validate` / `jarsigner -verify`), built from a CI-green `main` commit;
2. upload it with the Google Play Developer API (`edits.insert` -> `edits.bundles.upload` ->
   `edits.tracks.update` -> `edits.commit`) to the **internal** track only;
3. write the version code and track into the release record.

Promotion to closed, open or production tracks, and staged rollout percentages, stay manual in
Play Console: they are the owner's decision for each release.

## One-time setup (owner)

1. Google Cloud project linked to the Play Console developer account; enable the
   "Google Play Android Developer API".
2. Create a service account with no Cloud roles; create a JSON key.
3. Play Console -> Users and permissions -> invite the service account's e-mail with access to
   this app only and the single permission "Release apps to testing tracks" (no production
   releases, no financial data, no user management).
4. Store the JSON key outside the repository (for example
   `%USERPROFILE%\.mushukistan\play-uploader.json`, readable only by the owner's Windows account),
   and name it in the gitignored `scripts/deploy/local.env`.

## Risks and mitigations

| Risk | Mitigation |
| --- | --- |
| A leaked JSON key lets someone upload builds | testing-track permission only, one app only; the AAB still needs the upload-key signature, which stays on the owner's PC; rotate the key in Cloud Console and remove it in Play Console |
| A wrong or debug build reaches testers | pre-upload checks (package, version code, signature, release flags); internal track only |
| Version code consumed by a failed upload | the edit is only committed after every step succeeds; aborted edits consume nothing |
| An agent runs it unasked | same rule as server releases: only on the owner's explicit request for that build; the key is never readable by the agent unless the owner chooses so |
| API or policy changes on Google's side | fall back to the manual upload in Play Console |

## Not covered

Play Store listing, screenshots, release notes in several languages, and production rollouts stay
manual.
