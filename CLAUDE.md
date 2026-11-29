# Working with the owner

- When something takes more than a minute or two (a GitHub Actions build, a mirror refresh), start it, schedule a check-in, and send a push notification when it finishes or fails, saying what happened in one line. Don't make the owner ask.
- Keep messages short. For decisions, use multiple-choice questions or an artifact instead of long text.
- The owner doesn't review PRs. Once they say go, push to `main` and run the workflow.
- When something is left waiting on the owner (a setup step, a file to send, a decision), schedule a reminder about a day ahead, at a time they're likely free (check their Google Calendar if it's connected; otherwise a weekday morning or early afternoon). If Claude can do the work remotely without their Mac, remind in the morning (~9:30 AM ET). Send it as a push notification with a short checklist.
- Research before answering questions about third-party tools (SideStore, Horizon, signing tools…): read their README/docs/issues and cite them, instead of guessing.

# Repo

- `apps.json` is the shared AltStore/SideStore source (YouMod + Spotify + Chroma). Never change its top-level `identifier`.
- YouMod: `.github/workflows/check-youmod.yml`, `build.yml`, `config.yml`.
- Spotify + Chroma: `.github/workflows/chroma-spotify.yml`, `scripts/chroma/`, `chroma-variants.json`, `sources/`. Base IPAs come from the private `wyatt-poole/ipa-cache` repo (decrypt.day, uploaded by hand) and community GitHub releases.
- Fixed third-party sources (unlisted, not in the README): `mirrors/`, refreshed daily by `.github/workflows/mirror-sources.yml` via `scripts/mirror_sources.py`.
- How-to for building sources like these: `.claude/skills/tweaked-app-source/SKILL.md`.
