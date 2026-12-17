---
name: tailor-cv
description: >-
  Builds a 1-page ATS-friendly PDF CV (matching the job posting language) from
  an Applications/ note using only verified facts from Master-Profile.md and
  real project notes, with optional GitHub URL omission. Renders single-column
  HTML via headless Chrome/Chromium/Edge, checks 1 page and selectable text,
  saves in Generated-CVs/, updates the note and optional Google Sheet, and
  supports optional half-page Cover Letter PDFs and .rtf to .pdf transcript
  conversion.
---

# Tailor CV (1-Page ATS PDF, Cover Letter, and RTF Helper)

Generates a 1-page A4 `.pdf` CV tailored to a note in `Applications/` using only verified details from `Master-Profile.md` (and real project notes in the workspace). Also supports optional half-page cover letters and `.rtf -> .pdf` academic transcript conversion.

Follow `AGENTS.md`: never invent projects, jobs, GitHub links, certifications, grades, or technologies.

## Step-by-Step Procedure

### 1. Gather Sources
1. Read `config.md` (`cv_filename_prefix`, `cover_letter_filename_prefix`, `cv_language_mode`, `include_github_in_cv`, `sheets_enabled`, `spreadsheet_id`, `applications_tab`).
2. Read the target note in `Applications/` (requirements, matched/missing skills, `posting_language`).
3. Read `Master-Profile.md`. Check `## Projects` (and any linked real project notes); if none exist, omit the `PROJECTS` section.
4. Pick output language: if `cv_language_mode` is `auto`, match `posting_language`.

### 2. Fact Check and GitHub Rule
- **Contacts:** copy directly from `Master-Profile.md`. Include GitHub only if a real URL is present in `Master-Profile.md`, `include_github_in_cv` is `true`, and the user did not ask to hide it.
- **Technical skills:** only languages, fundamentals, and tools documented in `Master-Profile.md` or real project notes.
- **Education / Experience:** exact entries from `Master-Profile.md`; never pad dates, GPA, or titles.

### 3. Build Single-Column HTML (1 Page)
Write self-contained HTML + inline CSS to a scratch file (keep `Generated-CVs/` clean of temporary HTML):
- Semantic single-column markup (`<header>`, `<section>`, `<h1>`, `<h2>`, `<ul>`, `<li>`). No multi-column tables, sidebars, progress bars, images, `<script>` tags, or external fonts/CDNs. Use system sans-serif (`'Segoe UI', Arial, Helvetica, sans-serif`).
- A4 print layout: `@page { size: A4; margin: 13mm 15mm; }`, body `10pt-10.5pt`, line-height `1.38`, navy section headings (`#1B365D`).
- Sections: `SUMMARY`, `TECHNICAL SKILLS`, `EXPERIENCE`, `PROJECTS` *(only if real projects exist)*, `EDUCATION`, `LANGUAGES` *(if relevant; localized to target language)*.
- Tailoring: adapt the 3-4 line summary, reorder verified skills by relevance, frame real experience around transferable strengths, and keep word count around 260-400 words so it fits comfortably on 1 page.

### 4. Render and Verify PDF
1. Save the HTML draft to `<scratch_dir>/cv-build.html`.
2. Sanitize `<Company>` and `<Role>` (strip `/ \ : * ? " < > |`, control chars, and `..` segments), then export to `Generated-CVs/<cv_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf`:
   - Linux / macOS:
     ```sh
     sh ./.agents/skills/tailor-cv/scripts/html-to-pdf.sh \
       --input "<scratch_dir>/cv-build.html" \
       --output "Generated-CVs/<cv_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf"
     ```
   - Windows:
     ```powershell
     powershell -ExecutionPolicy Bypass -File ".\.agents\skills\tailor-cv\scripts\html-to-pdf.ps1" `
       -InputHtml "<scratch_dir>\cv-build.html" `
       -OutputPdf "Generated-CVs\<cv_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf"
     ```
3. If the verifier reports `> 1 page`, tighten text or spacing and re-run until `STATUS: OK`. Visually inspect the final PDF and delete the temporary `<scratch_dir>/cv-build.html`.

### 5. Optional Half-Page Cover Letter PDF
When requested:
1. Follow [`Templates/Cover-Letter-Template.md`](../../../Templates/Cover-Letter-Template.md): 160-220 words across 3 direct paragraphs, grounded strictly in `Master-Profile.md` and matching `include_github_in_cv`.
2. Render through `html-to-pdf.sh` / `html-to-pdf.ps1` into `Generated-CVs/<cover_letter_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf`, delete temp HTML, and set `cover_letter_file` in frontmatter.

### 6. Optional `.rtf -> .pdf` Document Conversion
Useful for transcripts, certificates, or other `.rtf` attachments:
- Linux / macOS (LibreOffice headless):
  ```sh
  sh ./.agents/scripts/rtf-to-pdf.sh --input "<path/to/transcript.rtf>" --output "Generated-CVs/Transcript.pdf"
  ```
- Windows (Word COM with LibreOffice fallback):
  ```powershell
  powershell -ExecutionPolicy Bypass -File ".\.agents\scripts\rtf-to-pdf.ps1" -InputRtf "<path\to\transcript.rtf>" -OutputPdf "Generated-CVs\Transcript.pdf"
  ```

### 7. Update Note, Optional Sheet, and Summary
1. Set `cv_file` (and `cover_letter_file` if built) in frontmatter, link the PDF under `## Tailored CV & Cover Letter`, and move `To review` -> `In preparation` (never `Applied`).
2. If `sheets_enabled: true`, update column `J` (`CV File`) via `gsheets mutate write`.
3. Report: generated PDF link(s), language, GitHub included/omitted, legitimate tailoring edits, excluded real skill gaps, and confirmation that nothing was fabricated.
