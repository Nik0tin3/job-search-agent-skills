---
name: interview-prep
description: >-
  Adds a prep kit to a qualifying Applications/ note (company notes, clarifying
  questions for benefits missing from the posting, 6 interview questions with
  honest answer outlines grounded in Master-Profile.md, a short recruiter
  outreach message, and tailored pre-screening answers). When explicitly asked,
  pre-fills an online form via browser and always stops before Submit/Apply.
---

# Interview Prep

Enriches a note in `Applications/` with company research, questions to ask about missing benefits, 6 honest interview Q&As, a short outreach draft, and tailored pre-screening answers. Only pre-fills web forms when explicitly asked, and always stops before submission.

Follow `AGENTS.md`: zero fabrication, never log JWT tokens or credentials, and never send or submit autonomously.

## Step-by-Step Procedure

### 1. Load Reference Files
1. Read `config.md`, `Master-Profile.md`, `Pre-Screening-Answers.md`, and the target note in `Applications/`.
2. Check if `Companies/<Company>.md`, `cv_file`, and `## Compensation, Schedule & Benefits` already exist.
3. Match `posting_language` for outreach text and pre-screening answers.

### 2. Build the 4-Part Prep-Kit
Add or update `## Interview & Application Prep-Kit` in the application note:

#### A. Company Notes and Missing-Benefits Questions
- Use `search_web` for verifiable public facts: product, company size, remote/hybrid policy, public tech stack, and watchpoints. Mark anything unverifiable.
- Check `## Compensation, Schedule & Benefits`: for each item marked *"Not mentioned in the posting - ask during interview"*, add a concise clarifying question to ask the interviewer.
- If `Companies/<Company>.md` does not exist, sanitize `<Company>` (strip `/ \ : * ? " < > |`, reject `..`), create a short company card, and link it via `[[Companies/<Company>]]`.

#### B. 6 Targeted Interview Questions
- 3 technical/problem-solving questions matched to the role and verified fundamentals in `Master-Profile.md` (including how to address missing stack tools honestly).
- 3 behavioral/motivational questions grounded in real studies, volunteering/experience, and schedule balance.
- Write answer outlines strictly from `Master-Profile.md` and `Pre-Screening-Answers.md`.

#### C. Short Recruiter Outreach Message
- 80-120 words max in the posting's language, plain and direct (no stiff buzzwords).
- If asked to put it in Gmail, create a draft only (`gmail mutate create-draft` / Gmail MCP `create_draft`). Never send without explicit approval after showing recipient, subject, and body.

#### D. Tailored Pre-Screening Answers
- Adapt `Pre-Screening-Answers.md` to the posting's questions (schedule/hours, Summer Internship dates if relevant, work mode, authorization, compensation, stack).
- Highlight any `[TO BE FILLED]` fields still missing.

### 3. Update Status
- Append a dated line to `## Activity Log` (never store personal JWT portal tokens).
- If a tailored CV PDF exists, set `status` to `Ready to apply` (otherwise `In preparation`). Never set `Applied`.
- If `sheets_enabled: true`, update column `H` (`Status`) in Google Sheets (neutralizing leading `=`, `+`, `-`, `@`).

### 4. Optional Browser Form Pre-Fill (Only When Explicitly Asked)
1. Validate `posting_url` is `https://` on a public domain (reject `http://`, `file://`, `javascript:`, loopback, link-local, and private RFC1918 IPs) and verify the final host matches the target company or a known ATS/job portal before entering personal data.
2. Ask the user for any required `[TO BE FILLED]` fields instead of guessing. Stage `Generated-CVs/<cv_file>` (and optional `cover_letter_file`) for upload.
3. Stop immediately if the form requires login or shows a CAPTCHA/anti-bot check. Never save credentials, never copy JWT redirect URLs back into notes, and **never click `Submit` / `Apply` / `Send Application`**.
4. Report every filled field, attached PDF(s), and blank fields, and let the user review and click Submit themselves. Set `status` to `Applied` only after confirmation.
