# Workspace Configuration (Example)

> Copy this file to `config.md` and replace the placeholder values with your own settings.
> `config.md` is listed in `.gitignore` so your personal Sheet ID, location, and preferences stay local.

---

## Gmail Integration

- `gmail_label`: `JobAlerts`
- `default_lookback`: `7d` *(e.g. `3d` for daily runs, `7d` for weekly runs)*
- `max_messages_per_run`: `20`

## Google Sheets Tracker (Optional)

- `sheets_enabled`: `true` *(set to `false` to use Obsidian Markdown notes only)*
- `spreadsheet_id`: `<YOUR_GOOGLE_SHEET_ID>`
- `applications_tab`: `Applications` *(columns `A:J`)*
- `skill_gap_tab`: `Skill-Gap` *(columns `A:C`)*

## Search & Filtering Constraints

- `base_city`: `Example City, Country`
- `max_commute_km`: `30` *(applies ONLY to on-site or hybrid roles)*
- `allow_full_remote_anywhere`: `true` *(no distance cap for genuinely Full Remote roles)*
- `work_schedule_mode`: `part-time-only` *(options: `part-time-only`, `full-time`, `any`)*
- `target_weekly_hours`: `12-20`
- `reject_full_time_only`: `true` *(hard cap score <= 40 for strict 40h full-time roles)*
- `reject_unpaid_internships`: `true` *(hard cap score <= 40 for unpaid internships)*
- `max_posting_age_days`: `30`
- `min_save_score`: `65` *(only offers scoring >= this threshold create notes & tracker rows)*

## CV Generation Settings

- `cv_filename_prefix`: `CV-Alex-Rivera` *(replace with `CV-FirstName-LastName`)*
- `cv_language_mode`: `auto` *(`auto` matches the job posting language; or force `en` / `it` / etc.)*
