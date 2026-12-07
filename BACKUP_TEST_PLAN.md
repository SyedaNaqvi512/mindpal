# Backup and restore: test plan (Part 13d)

Run these on your phone after the 13a, 13b, 13c and 13d branches are merged and the backend is running.
Tick each one. Take a screenshot of the result for your Week 10 report (the OWASP and data-protection section).
Use two test accounts, A and B. Do not use your real journal.

| # | Scenario | What you do | What must happen |
|---|---|---|---|
| 1 | First backup | Account A: add 3 entries and 1 exercise. Settings > Backup and restore > Set up backup. Passphrase, copy the recovery key, tick, Turn on. | "Backup is on", last backup "just now". |
| 2 | Reinstall, passphrase | Uninstall the app, `flutter run`, sign in as A. Backup and restore > Restore backup > passphrase. | The 3 entries, the exercise and the theme are back. |
| 3 | Reinstall, recovery key | Uninstall again, sign in as A, restore with the recovery key. | Same data back. |
| 4 | Wrong passphrase | Restore with a wrong passphrase. | A clear message. Nothing on the phone changes. |
| 5 | Wrong recovery key | Type a valid-looking but wrong key; also type a key with a wrong letter (0 or 9). | Clear messages. Nothing changes. |
| 6 | Another account | Sign in as B on the same phone. Open Backup and restore. | B sees "Your journal is only on this phone". B never sees A's backup or data. |
| 7 | B's own backup | B sets up backup (a different passphrase). Sign out, sign in as A. | A's data and A's backup state are unchanged. |
| 8 | Restore with local data | On A, add a new entry, then restore the old backup. | A message says what will be replaced. Cancel leaves everything as it was. |
| 9 | Out of date | On A, add an entry. Open Backup and restore. | "You have changes that are not backed up yet." Back up now clears it. |
| 10 | Two phones (or phone and emulator) | Sign in as A on a second device, restore, add an entry, Back up now. On the first device tap Back up now. | The first device is told a newer backup exists and offers Restore it, Replace it, Cancel. Nothing is overwritten silently. |
| 11 | Automatic backup | Turn on Automatic weekly backup. (To test sooner, set the phone date forward 8 days after adding an entry, and keep the app open for 20 seconds.) | A backup is saved by itself. Turn the phone date back after. |
| 12 | Automatic backup, no network | Turn on airplane mode, repeat 11. | Backup screen says the last automatic backup did not finish and why. No crash. |
| 13 | Change passphrase | Change the passphrase. Uninstall, sign in, restore with the NEW passphrase, then once with the recovery key. | Both work. The old passphrase no longer does. |
| 14 | Delete cloud backup | Delete cloud backup. Uninstall, sign in. | "Your journal is only on this phone". Nothing to restore. |
| 15 | Delete account | With backup on, delete the account (Settings > Delete account). Check the server table `user_backups`. | The row for that account is gone straight away. |
| 16 | Interrupted upload | Start Back up now, switch on airplane mode at once. | A clear error. Revision and last backup time unchanged. Trying again later works. |
| 17 | Server never sees text | In the server database run `SELECT user_id, revision, size_bytes FROM user_backups;` and `SELECT encode(substring(data from 1 for 60),'escape') FROM user_backups;` | Only sizes and unreadable bytes. No journal words, no passphrase. |

## Quick server-side checks (PowerShell or curl, with a valid token)

- `GET /backup/info` without a token: 401.
- Account B's token cannot read or change A's backup: there is no way to name another account, so the answer is always about B's own.
- `PUT /backup` with a stale `X-Backup-Expected-Revision`: 409 `backup_conflict`.
- `PUT /backup` with a body over 8 MB: 413 `backup_too_large`.
- More than 60 requests in an hour from one account: 429.

## If something fails

Write down the number above, what you did, and what you saw (a screenshot helps), and send it to me. Do not repeat steps that replace data until the cause is clear.
