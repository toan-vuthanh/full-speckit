# End-to-end usage workflow

**English** | [Tiếng Việt](USAGE.md)

> How to invoke: Claude Code/GitHub Copilot use `/speckit-...`; Codex uses `$speckit-...`. The document below writes skill names without the `/` or `$` character.

## 1. Set up the project foundation

1. Choose a profile based on the project type.
2. Run `install.ps1` or `install.sh` in the customer repository.
3. Run `speckit-doctor-check` to confirm the structure, agent integration and extensions.
4. Create or update the constitution with `speckit-constitution`.
5. For projects with many features, run `speckit-roadmap-write` to create `.specify/memory/roadmap.md`.

## 2. New project flow

1. Discovery: use `speckit-discovery-feasibility`, `speckit-discovery-techselect` while technical decisions are still unclear.
2. Architecture: use `speckit-arch-full-generate` to create the 4+1 views.
3. Specification: run `speckit-specify` for a feature with an independent outcome.
4. Clarification: run `speckit-clarify`, then finalize the acceptance criteria.
5. Estimation: run `speckit-scope-estimate` and confirm the scope with the customer.
6. Planning: run `speckit-plan`; accept the security review after the plan.
7. Task breakdown: run `speckit-tasks`; if using Jira, approve the hierarchy before running `speckit-jira-specstoissues`.
8. Consistency: run `speckit-analyze` and `speckit-ci-guard-check`.
9. Implementation: run `speckit-implement` in small groups of tasks.
10. Quality: run `speckit-verify-run`, `speckit-qa-run`, `speckit-ripple-scan` and `speckit-security-review-branch`.
11. Traceability: run `speckit-jira-sync-status` or GitHub Issues sync.
12. Delivery: run `speckit-pr-bridge-generate`, review the checklist and open a pull request.
13. Close-out: run `speckit-roadmap-debrief`, `speckit-ci-guard-drift` and save the token report when cost optimization is needed.

## 3. Taking over an existing project flow

1. Check out the correct handover branch and run the existing tests/build to capture a baseline.
2. Run `speckit-brownfield-scan` to identify the stack, conventions and modules.
3. Run `speckit-discovery-codebase` to record risks, dependencies and areas lacking tests.
4. Use `speckit-arch-full-reverse` to reconstruct the architecture from the existing code.
5. Run `speckit-brownfield-bootstrap`, review the constitution and the generated artifacts.
6. Split business domains into large features in the roadmap; each small, independently releasable outcome is its own spec folder.
7. Migrate slice by slice with `speckit-brownfield-migrate`; there is no need to rewrite all documentation at once.
8. For a theme change, create a separate spec covering design tokens, component coverage, responsive states, accessibility, visual regression and a rollback plan.
9. After implementation, run QA on representative pages, ripple scan, security review and drift check.

## 4. Jira ticket support flow

1. Query tickets by project, assignee and status; read the description, comments, links and attachments.
2. Determine the type of work:
   - very small: `speckit-tinyspec-classify` then `speckit-tinyspec-tinyspec`;
   - bug: `speckit-bugfix-report`, `speckit-bugfix-patch`;
   - feature/change request: full flow `specify -> clarify -> plan -> tasks`.
3. Record the Jira key in the branch, spec metadata, commits and pull request.
4. Move the ticket to In Progress only when work starts, following the project's rules.
5. Implement and update the task checkboxes; run verify, QA, security review and ripple scan.
6. Sync with `speckit-jira-sync-status`.
7. The Jira comment includes a summary, file/module scope, test evidence, PR link, known limitations and a deployment note.
8. Close the ticket only when the acceptance criteria are met and the deployment status fits the customer's workflow.

## 5. Organizing large and small features

```text
.specify/memory/roadmap.md
specs/
  001-destination-platform/       # large capability/feature
    spec.md
    plan.md
    tasks.md
  002-attraction-detail/          # releasable vertical slice
    spec.md
    plan.md
    tasks.md
  003-theme-refresh/              # independent change
    spec.md
    plan.md
    tasks.md
```

The roadmap holds the relationships between capabilities. Orchestrator provides a dashboard and detects conflicts between features. Scope tracks estimates/creep. Refine updates an existing spec and propagates changes down to plan/tasks.

## 6. Minimum quality gate before merge

- Requirements and acceptance criteria trace to tasks and tests.
- `speckit-analyze` has no remaining critical findings.
- `speckit-verify-run` and the test suite pass.
- QA evidence is stored according to the project's rules.
- Merge-blocking security findings have been resolved or have an approved exception.
- Jira/GitHub Issue, spec, code and PR are linked both ways.
- `speckit-ci-guard-drift` reports no unexplained drift.

