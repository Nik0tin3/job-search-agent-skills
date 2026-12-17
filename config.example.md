# Workspace Configuration (Example)

Copy this file to `config.md` (or run `setup.sh` / `setup.ps1`) and replace `<YOUR_...>` values.
`config.md` is gitignored and read by both the skills and `.agents/scripts/pre-collect.py`.

## Gmail

- `gmail_label`: `JobAlerts`
- `gmail_extra_senders`: `donotreply@jobalert.indeed.com, donotreply@match.indeed.com, jobalerts-noreply@linkedin.com`
- `default_lookback`: `3d` *(covers missed days; seen-ID cache skips already-processed messages)*
- `max_messages_per_run`: `25`

## Google Sheets (Optional)

- `sheets_enabled`: `false` *(set `true` and fill `spreadsheet_id` to sync with Google Sheets)*
- `spreadsheet_id`: `<YOUR_GOOGLE_SHEET_ID>`
- `applications_tab`: `Applications` *(columns `A:J`)*
- `skill_gap_tab`: `Skill-Gap` *(columns `A:C`)*

## Target Role and Filters

- `target_profile_mode`: `junior` *(options: `full-time`, `junior`, `student-internship`)*
- `base_city`: `<YOUR_CITY>, <YOUR_COUNTRY>`
- `max_commute_km`: `30` *(applies to on-site and hybrid roles)*
- `allow_full_remote_anywhere`: `true` *(confirmed 100% remote roles)*
- `work_schedule_mode`: `any` *(options: `full-time`, `part-time-only`, `any`)*
- `target_weekly_hours`: `40` *(e.g. `12-20` when `work_schedule_mode` is `part-time-only`)*
- `reject_full_time_only`: `false` *(set `true` for part-time student searches)*
- `summer_internship_exception`: `false` *(optional: set `true` in student mode to allow paid 8-14 week June-September summer internships)*
- `summer_internship_weeks`: `8-14`
- `summer_internship_months`: `June-September`
- `reject_unpaid_internships`: `true`
- `reject_protected_category_only`: `false` *(optional: set `true` if using `pre_filter_protected_category_keywords`)*
- `max_posting_age_days`: `30`
- `min_save_score`: `75`

## Languages and Pre-Collector Keywords

Non-IT matches are bypassed whenever the job title matches `software_title_safeguard_keywords`.

- `owned_languages`: `English:Native`
- `pre_filter_foreign_lang_keywords`: `` *(optional comma-separated keywords for languages you do not speak)*
- `pre_filter_protected_category_keywords`: `` *(optional region-specific reserved-category keywords)*
- `pre_filter_aggregator_keywords`: `` *(optional aggregator names to skip)*
- `pre_filter_non_it_keywords`: `accountant, accounting, bookkeeping, cashier, warehouse worker, store clerk, call center, telemarketing, receptionist, waitress, waiter, barista, chef, driver, courier, nurse, pharmacist, hairdresser, beautician, sales representative, human resources, payroll specialist, back office`
- `software_title_safeguard_keywords`: `software, developer, engineer, programming, programmer, firmware, embedded, backend, frontend, full stack, full-stack, devops, sre, sde, swe, java, c++, python, rust, golang, cloud, data engineer, computer science`

## Reply Monitor and Portal Reminders

- `stale_applied_reminder_days`: `7`
- `tracked_watch_companies`: `` *(optional extra company names beyond `Applications/*.md` and Sheets)*
- `silent_ats_portals`: `LinkedIn Messaging|https://www.linkedin.com/messaging/, Indeed Messages|https://messages.indeed.com`
- `watch_phone_prefixes`: `` *(optional, e.g. `+1, +44`)*

## CV and Cover Letter

- `cv_filename_prefix`: `CV-Jordan-Taylor`
- `cover_letter_filename_prefix`: `CoverLetter-Jordan-Taylor`
- `cv_language_mode`: `auto` *(`auto` matches posting language, or force `en` / `de` / `fr` / etc.)*
- `include_github_in_cv`: `true` *(set `false` to omit GitHub from generated CVs even if listed in `Master-Profile.md`)*
