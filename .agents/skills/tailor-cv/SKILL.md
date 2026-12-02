---
name: tailor-cv
description: >-
  Tailors a 1-page ATS-friendly PDF CV (matching the job posting language) from
  an Applications/ note using ONLY verified facts from Master-Profile.md and real
  project notes in the Vault. Renders a clean single-column PDF via headless
  Chrome/Edge, verifies 1 page and selectable ATS text, saves it in Generated-CVs/,
  links it in the application note and optional Google Sheet tracker, and summarizes
  edits and real skill gaps. Use when the user asks to adapt, tailor, or generate
  a CV for a specific job offer.
---

# Tailor CV (1-Page ATS-Friendly PDF, Zero Fabrication)

This skill generates a submission-ready **1-page A4 `.pdf` CV** (clean single-column layout, selectable ATS-readable text) tailored to a specific note in `Applications/`, using **exclusively** verified facts from `Master-Profile.md` (and any real project notes explicitly added by the user).

Always enforce `AGENTS.md`: **never invent projects, jobs, GitHub links, certifications, grades, or technologies**.

---

## Step-by-Step Procedure

### 1. Gather Mandatory Sources
1. Read `config.md` (`cv_filename_prefix`, `cv_language_mode`, `sheets_enabled`, `spreadsheet_id`, `applications_tab`).
2. Read the target application note in `Applications/` (frontmatter, requirements, matched skills, missing skills, `posting_language`).
3. Read `Master-Profile.md` as the primary source of truth.
4. Check `## Projects` in `Master-Profile.md` (and any linked real project notes in the vault). If no real projects exist, **omit** the `PROJECTS` section completely.
5. Determine output language:
   - If `cv_language_mode` is `auto`, match `posting_language` from the application note (e.g., `EN` for English postings, `IT` for Italian postings, etc.).
   - If mixed-language posting, use the primary language of the description and state it in the summary.

### 2. Pre-Write Anti-Hallucination Checklist
Verify every section before drafting HTML:
- **Contact details:** Full Name, Location, Email, Phone, LinkedIn directly from `Master-Profile.md`. **Include GitHub/Portfolio ONLY if a real URL is present in `Master-Profile.md`**; otherwise omit it.
- **Technical skills:** ONLY languages, fundamentals, and tools documented in `Master-Profile.md` (or verified real project notes). Never add technologies from the job posting if absent from the profile.
- **Education:** Exact institution, degree, and status from `Master-Profile.md`. Never fabricate GPA, honors, or graduation dates.
- **Experience / Volunteering:** ONLY real entries listed in `Master-Profile.md`.

### 3. Build ATS-Safe Single-Column HTML (1 Page)
Write clean, self-contained HTML + inline CSS to a temporary/scratch file (keeping `Generated-CVs/` free of intermediate files):
- **Single-column semantic HTML:** use `<header>`, `<section>`, `<h1>`, `<h2>`, `<ul>`, `<li>`. **No** multi-column tables, no graphic sidebars, no skill progress bars, no icons/images, **no `<script>` tags**, and no external webfont/CDN loads (use crisp system sans-serif stack: `'Segoe UI', Arial, Helvetica, sans-serif`).
- **A4 print geometry:** `@page { size: A4; margin: 13mm 15mm; }`, body `10pt`–`10.5pt`, line-height `1.38`, uppercase navy section headers (`#1B365D`) with subtle bottom divider.
- **Standard ATS sections:** `SUMMARY`, `EDUCATION`, `TECHNICAL SKILLS`, `PROJECTS` *(only if real projects exist)*, `EXPERIENCE & VOLUNTEERING`, `LANGUAGES`, `INTERESTS` *(localize headings naturally when generating a non-English CV)*.
- **Legitimate tailoring:**
  - Adapt the 3–4 line `SUMMARY` to the company domain and role while staying faithful to `Master-Profile.md`.
  - Reorder verified skills so the most relevant ones appear first.
  - Reframe real experience bullets to highlight genuinely relevant transferable strengths (analytical thinking, structured problem solving, clear communication).
  - Mirror job-posting keywords **only** when they accurately describe verified skills.
- **Strict 1-page ceiling:** ~260–400 words so the rendered PDF fits comfortably on **1 single A4 page**.

### 4. Export & Verify the PDF in `Generated-CVs/`
1. Save the UTF-8 HTML draft in the scratch/temp directory (e.g., `<scratch_dir>\cv-build.html`).
2. Sanitize `<Company>` and `<Role>` strictly (strip/replace `/ \ : * ? " < > |`, control characters, and any `..` path-traversal segments) before building the output filename (`<cv_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf`), then render the PDF into `Generated-CVs/` using the bundled helper script for your OS:
   - **Windows (PowerShell):** [html-to-pdf.ps1](./scripts/html-to-pdf.ps1)
     ```powershell
     powershell -ExecutionPolicy Bypass -File ".\.agents\skills\tailor-cv\scripts\html-to-pdf.ps1" `
       -InputHtml "<scratch_dir>\cv-build.html" `
       -OutputPdf "Generated-CVs\<cv_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf"
     ```
   - **macOS / Linux (POSIX sh):** [html-to-pdf.sh](./scripts/html-to-pdf.sh)
     ```sh
     sh ./.agents/skills/tailor-cv/scripts/html-to-pdf.sh \
       --input "<scratch_dir>/cv-build.html" \
       --output "Generated-CVs/<cv_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf"
     ```
3. **Mandatory automated + visual verification & cleanup:**
   - Both scripts reject quotes/control characters in paths, enforce `.html`/`.htm` input and `.pdf` output, block active/embedded/external-resource HTML (`<script>`, `<iframe>`, `<img>`, `<link>`, `<svg>`, `<meta http-equiv>`, inline `on*=` handlers, `src=`, `javascript:`/`data:`/`file:` URIs, CSS `@import`, CSS `url()`) while preserving clickable `<a href="https://...">` links, export via headless Chrome/Chromium/Edge (sandbox enabled), and verify via `pdfinfo`/`pdftotext` (or Python `fitz`/`pypdf`) that the PDF is **strictly 1 page** and contains **selectable ATS-readable text**.
   - If the script reports `> 1 page`, tighten wording or CSS spacing in the HTML and re-run until `STATUS: OK (1 page...)`.
   - Visually inspect the final PDF (using your agent's PDF viewer/read tool such as `read_file`, or by opening the generated PDF / rendering a preview image) to verify clean layout, balanced whitespace, and zero clipping.
   - Delete the temporary `<scratch_dir>/cv-build.html` draft once the final PDF is verified so no stale personal HTML remains on disk.

### 5. Update Application Note & Optional Google Sheet
1. Update the note in `Applications/`:
   - Set `cv_file` in YAML frontmatter to the generated `.pdf` filename.
   - Add a clickable link to the PDF under `## Tailored CV`.
   - If `status` is `To review`, update it to `In preparation` (never `Applied`).
2. If `sheets_enabled` is `true` and the application exists in the Google Sheet, update cell `J` (`CV File`) for that row via `gsheets mutate write`.

### 6. Mandatory Summary
Reply to the user with:
1. **Generated PDF:** clickable link to `Generated-CVs/...pdf`, language used, and confirmation (`1 page · selectable ATS text verified`).
2. **Tailoring applied:** concise list of legitimate adjustments (summary focus, skill ordering, aligned keywords).
3. **Real skill gaps:** transparent list of job requirements intentionally **excluded** from the CV because they are missing from `Master-Profile.md`, with practical interview/study notes.
4. **Compliance confirmation:** explicit statement that zero projects, technologies, credentials, or GitHub URLs were fabricated.
