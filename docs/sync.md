# Sync

`bootleg sync` cross-posts new TikToks to YouTube in one step. It replaces
the download → pick → schedule → upload routine in [YouTube](youtube.md#uploading-a-batch).

```bash
bootleg sync             # asks once before scheduling and uploading
bootleg sync --review    # check each video's title, description and date first
bootleg sync --dry-run   # download new posts and show the plan; schedule nothing
```

## What it does

1. **Checks the YouTube login.** It refreshes the token right away, so an
   expired login (every 7 days while the Google Cloud app is in Testing mode)
   is caught up front. If it has expired, the browser login opens there and
   then, and sync carries on afterwards.
2. **Downloads new posts** from `sync.profile`, like
   `bootleg tiktok download PROFILE_URL`.
3. **Finds posts not on YouTube yet.** These are downloaded videos that no
   batch has a row for and that are no older than the newest post already
   scheduled. Older posts you never cross-posted are left alone. Photo posts
   are skipped. Rows are matched to posts by name: a batch's
   `NN-<slug>.mp4` is named after the post it came from.
4. **Schedules them** one a day, starting the day after the last scheduled
   video (or tomorrow, if that's later), at `youtube.publish_time`. Each goes
   in the batch for the month it publishes in (`batches/2026-12`,
   `batches/2027-01`, ...), created if needed. Rows already in a batch are
   left exactly as they are; new ones are added at the end.
5. **Uploads** everything in the batches that isn't uploaded yet, including
   rows left over from an earlier run that failed.

Without `--review`, it lists the plan and asks `Schedule and upload N
video(s)? [y/N]` (`--yes` skips the question).

## Titles

Each video gets a suggested title from its caption:

| Caption starts | Title |
|---|---|
| `Dovetailed stool pt. 5 Cutting the joinery...` | Dovetailed Stool Pt. 5 |
| `Pt 3 of Art Deco Dovetails Is there...` | Art Deco Dovetails Pt. 3 |
| `Woodworking Vocab: Witness Mark A few...` | Woodworking Vocab: Witness Mark |
| `I adore a sharp chisel.  Although...` | I adore a sharp chisel |
| `Showing off my mallet My friend Kevin...` | Showing off my mallet |

Otherwise it's the first sentence, shortened to YouTube's 100-character limit.
The description is the full caption plus a credit line for someone else's
sound, as with `bootleg youtube schedule`.

Titles and descriptions are checked against YouTube's limits before anything
is scheduled: title 1–100 characters on one line, description at most 5000
bytes, no `<` or `>` in either. Without `--review`, a video that fails stops
the run with a pointer to `--review`.

## Reviewing

With `--review`, each video gets its own prompt:

```
── 1 of 2 ── Mon Dec 14, 2026 at 19:00 America/New_York ─────────────────
   deadrunwoodworks-2026-12-01-making-a-dovetailed-step-stool-four-pieces-of

Original (TikTok caption)
  Making a Dovetailed Step Stool Four pieces of wood and ...
  Sound: original sound - C. Sexton (own audio)

Updated (YouTube)
  Title:       Making a Dovetailed Step Stool Four pieces of wood and an… (96/100)
  Publishes:   Mon Dec 14, 2026 at 19:00 America/New_York
  Description:
    Making a Dovetailed Step Stool Four pieces of wood and ...

[a]ccept  [e]dit  [s]kip  [q]uit:
```

- **accept** keeps the title and description shown.
- **edit** opens `$VISUAL` or `$EDITOR` (falling back to `vi`) with the title
  on the first line and the description after a blank line. Notes below the
  `>8` line (the publish date, the limits, the original caption) are
  ignored. When you save and quit, the edit is checked:
  - if it breaks a limit, the problems are listed, and you can **edit again**
    (starting from what you wrote) or **discard** the changes;
  - if it's fine, it's shown as original vs. updated for a final **accept**,
    **edit again**, or **discard** (back to the suggestion).
- **skip** leaves the video out. The videos after it move up a day, so the
  schedule has no gaps, and the skipped post comes up again next sync.
- **quit** stops without scheduling or uploading anything.

Hashtags in the description become the video's tags (plus `shorts`), so
editing them changes the tags too.

## Reviewing outside a terminal

`--review` needs an interactive terminal. To review somewhere else, such as in
a Claude Code conversation, use a
plan file:

```bash
bootleg sync --plan batches/sync-plan.yml    # download, write the plan, schedule nothing
# edit batches/sync-plan.yml
bootleg sync --apply batches/sync-plan.yml   # schedule and upload it, as edited
```

The plan is YAML, with one entry per video:

```yaml
start: '2026-12-14'
videos:
- post: /Users/me/src/bootleg/downloads/someuser-2026-12-01-making-a-dovetailed-step-stool-four-pieces-of
  publishes: '2026-12-14'          # reference only
  original: Making a Dovetailed Step Stool Four pieces of wood and ...
  sound: original sound - someone  # reference only
  title: Making a Dovetailed Step Stool
  description: |-
    Making a Dovetailed Step Stool Four pieces of wood and ...

    Original sound by someone (TikTok)
  skip: false
```

- Edit `title` and `description`.
- Set `skip: true` (or delete the entry) to leave a video out.
- Reorder the entries to change the order. On apply, dates are given out in
  file order, one a day from `start`, closing up over skipped videos.

`--apply` doesn't check TikTok. It checks the plan against YouTube's limits,
and refuses if the batches have changed since the plan was made (the next open
date has moved, or a post in it has been scheduled since). Make a new plan if
that happens. `--plan` checks the login without opening a browser; `--apply`
opens the login if it's needed.

## Configuration

Under the `sync:` key in `.bootleg.yml`:

```yaml
sync:
  profile: "@someuser"       # TikTok profile to check (or its URL); required
  batches_dir: ~/src/bootleg/batches   # default: ./batches
```

The download directory comes from `tiktok: output_dir`. The publish time,
timezone, category and default tags come from the `youtube:` section.

| Flag | Description |
|------|-------------|
| `--review` | Go through each video before scheduling (needs a terminal) |
| `--plan FILE` | Write the plan to FILE for review; schedule nothing |
| `--apply FILE` | Schedule and upload the videos in a plan FILE, as edited |
| `--dry-run` | Download new posts and show the plan, but schedule and upload nothing |
| `-y`, `--yes` | Don't ask before scheduling and uploading |
| `--since DATE` | Consider posts from DATE on, instead of from the newest scheduled post. Needed the first time, before any batch exists |
| `--no-download` | Don't check TikTok; schedule from what's already downloaded |
| `--no-browser` | If a login is needed, print its URL instead of opening it |
