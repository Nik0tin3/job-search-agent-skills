# Half-Page Cover Letter Template

Use this when a posting asks for a cover letter (or when requested in `tailor-cv`). Render through `html-to-pdf.sh` / `html-to-pdf.ps1` to verify 1 page and selectable text.

## Guidelines

1. Keep it to 160-220 words (half an A4 page, 3 short paragraphs).
2. Ground every fact in `Master-Profile.md`. Never pad projects, experience, grades, or stack familiarity.
3. Keep the tone direct and avoid generic filler.
4. Respect `include_github_in_cv` from `config.md` in the header.

## Structure

- **Paragraph 1 (2-3 sentences):** Role, company, and why the engineering domain fits your background.
- **Paragraph 2 (3-4 sentences):** 2-3 concrete facts from `Master-Profile.md` (experience, projects, core stack) plus a brief honest note on tools you are still learning.
- **Paragraph 3 (2 sentences):** Real availability and a plain closing.

## HTML Template

See [examples/sample-cover-letter.html](../examples/sample-cover-letter.html) for the ready-to-render HTML file. Save your tailored copy to a scratch directory (e.g. `<scratch_dir>/cover-letter-build.html`), export to `Generated-CVs/<cover_letter_filename_prefix>-<Company>-<Role>-<LANG>-YYYY-MM-DD.pdf`, and remove the temporary HTML afterwards.
