# AI Enforcer — Architecture Specification

## Project Overview

An orchestrated multi-LLM pipeline for Rails 8.1+ development that replaces the single-LLM-does-everything approach with specialized roles, systematic troubleshooting, RAG-grounded knowledge, and human-in-the-loop escalation.

### Core Problem

LLMs coding solo fail at:

- Systematic troubleshooting (skip obvious checks, chase exotic fixes)
- Staying current with framework conventions (training data polluted with legacy patterns)
- Self-correcting (same model repeats same mistakes)
- Knowing when to stop and ask a human

---

## System Architecture

### Roles (7 total)

```
┌─────────────────────────────────────────────────────────┐
│                     COORDINATOR                         │
│           (orchestrates all roles, manages state)       │
└──────┬──────────────────────────────────────────────────┘
       │
       ▼
┌─────────────┐    ┌───────────────────┐    ┌───────────┐
│   PLANNER   │───▶│ STANDARDS ENFORCER│───▶│   CODER   │
│             │    │  (spec validation) │    │(rotatable)│
└─────────────┘    └───────────────────┘    └─────┬─────┘
                                                   │
                   ┌───────────────────┐           │
                   │ STANDARDS ENFORCER│◀──────────┘
                   │  (code review)    │
                   └────────┬──────────┘
                            │
                   ┌────────▼──────────┐    ┌──────────────┐
                   │    REVIEWER       │───▶│  TEST WRITER │
                   │ (wiring checks)   │    │              │
                   └───────────────────┘    └──────┬───────┘
                                                   │
                   ┌───────────────────┐           │
                   │  TROUBLESHOOTER   │◀──(on failure)
                   │(extended thinking)│
                   └───────────────────┘
```

---

## Pipeline Flow

```
START → Planner → Standards Enforcer (spec) → Coder → Standards Enforcer (code)
     → Reviewer → Test Writer → [run tests]
     → pass: DONE
     → fail: Coder again (up to 3 strikes) → Troubleshooter → rotate Coder
     → all 3 coders exhausted: escalate to human
```

---

## Role Assignments

| Role               | Model     | Extended Thinking | Notes                                      |
|--------------------|-----------|-------------------|--------------------------------------------|
| Coordinator        | Opus      | OFF               | Reliable instruction following             |
| Planner            | Opus      | ON (8k budget)    | Decomposition benefits from deep reasoning |
| Standards Enforcer | Haiku     | OFF               | Pattern matching, cheap and fast           |
| Coder A            | Sonnet    | OFF               | Workhorse                                  |
| Coder B            | Sonnet    | OFF               | (spec: different provider for diversity)   |
| Coder C            | Sonnet    | OFF               | (spec: third provider for diversity)       |
| Reviewer           | Haiku     | OFF               | Checklist execution                        |
| Test Writer        | Sonnet    | OFF               | Good code generation                       |
| Troubleshooter     | Opus      | ON (12k budget)   | Systematic reasoning critical              |

---

## Strike / Escalation System

- Each Coder gets **3 attempts** per rotation
- After 3 strikes → Troubleshooter diagnoses → rotate to next Coder
- After **3 Coder rotations fail** (9 total attempts) → **human escalation**
- Immediate escalation if Troubleshooter identifies a spec-level problem

---

## Git Strategy

### Branch naming
```
pipeline/{feature-slug}/{timestamp}
e.g. pipeline/create-blog-posts/20260308-143022
```

### Commit format
```
[{ROLE}][{attempt}] {description}
```

### Every stage produces a commit:
| Role               | What's committed                            |
|--------------------|---------------------------------------------|
| Planner            | `.pipeline/pipeline_spec.yml`               |
| Standards Enforcer | `.pipeline/standards_review_{mode}_{n}.yml` |
| Coder              | Actual Rails files                          |
| Reviewer           | `.pipeline/review_checklist_{n}.yml`        |
| Test Writer        | `spec/` files                               |
| Troubleshooter     | `.pipeline/diagnosis_{n}.yml`               |
| Coordinator        | `.pipeline/session.yml` (updated each step) |

### `.pipeline/session.yml` format
```yaml
session:
  id: "20260308-143022"
  feature: "create blog posts with tags"
  status: "in_progress"  # pending, in_progress, completed, failed, escalated
  started_at: "2026-03-08T14:30:22Z"
  completed_at: null
  total_attempts: 0
  total_cost_cents: 0

steps:
  - role: planner
    model: claude-opus-4-6
    attempt: 1
    status: passed
    commit: "abc1234"
    duration_seconds: 12
    input_tokens: 3400
    output_tokens: 800
    cost_cents: 6
    notes: "Spec generated for: ..."

escalations: []
```

---

## GitHub / PR Strategy

- Draft PR created immediately at pipeline start
- Each role posts a PR comment as it runs
- Success: mark ready for review, label `pipeline-complete`
- Escalation: label `pipeline-escalated` + `needs-human`, title prepended with `[NEEDS HUMAN]`
- PR body auto-updated at end with full summary or escalation report

---

## Implementation Phases

### Phase 1: Foundation ✅ (mostly complete)
- [x] Rails 8.1 project
- [x] Convention skill document (`lib/pipeline/convention_document.rb`)
- [x] Coordinator state machine
- [x] Git strategy: branch creation, structured commits
- [x] Full pipeline: Plan → Standards → Code → Review → Test → Troubleshoot
- [x] Strike system (3 per coder, 3 coder rotation)
- [x] Web UI (sessions index/show, start pipeline)
- [ ] Every stage produces a commit (Planner + StandardsEnforcer currently don't commit)
- [ ] `.pipeline/session.yml` running log maintained by Coordinator

### Phase 2: Rotation, Escalation & PRs ✅ (mostly complete)
- [x] Coder rotation with strike tracking
- [x] Troubleshooter with diagnostic tree
- [x] GitHub API integration (Octokit)
- [x] Draft PR at pipeline start, live comment updates
- [x] Escalation PR with `needs-human` labeling
- [ ] Pipeline resume (`pipeline resume --from=stage --branch=...`)
- [ ] Configurable review modes (auto / always_review / escalation_only via `.pipeline/config.yml`)
- [ ] Infinite loop guard on spec rejection (Planner ↔ Standards Enforcer)
- [ ] PR live comments from individual roles (not just Coordinator)

### Phase 3: RAG (not started)
- [ ] Switch to PostgreSQL + pgvector
- [ ] `neighbor` gem
- [ ] Corpus ingestion (Rails guides, changelogs, Hotwire docs)
- [ ] RAG retrieval injected per role
- [ ] Weekly automated refresh

### Phase 4: Polish (not started)
- [ ] Performance metrics (success rate, avg attempts, escalation rate)
- [ ] Fine-tune prompts from real failure patterns
- [ ] Pipeline replay from any commit point
- [ ] Git audit tools (compare coder approaches)

---

## Key Files

```
app/jobs/pipeline/
  coordinator_job.rb     — orchestrates everything
  planner_job.rb         — Opus + extended thinking, writes pipeline_spec.yml
  standards_enforcer_job.rb — Haiku, checks spec + code
  coder_job.rb           — Sonnet, writes Rails files
  reviewer_job.rb        — Haiku, wiring checklist
  test_writer_job.rb     — Sonnet, writes spec/ files
  troubleshooter_job.rb  — Opus + extended thinking, diagnosis
  base_job.rb            — shared helpers (claude, log_step, broadcast, etc.)

lib/pipeline/
  claude_client.rb       — Anthropic API wrapper
  convention_document.rb — Rails 8.1 hard constraints injected into all prompts
  git_service.rb         — branch, commit, write_pipeline_file
  git_hub_service.rb     — Octokit PR/label/comment wrapper
  prompts.rb             — all system prompts + message builders

app/models/
  pipeline_session.rb    — session with status enum, strike/coder logic
  pipeline_step.rb       — individual step with role, status, tokens, cost
```

## Open Questions (from original spec)

1. **RAG hosting**: self-hosted PostgreSQL + pgvector or cloud?
2. **Coder diversity**: different providers (GPT-4o, Gemini) vs same provider different prompts?
3. **Review mode default**: start with `always_review` while building trust?
4. **CLI**: currently web UI only — add CLI later?
