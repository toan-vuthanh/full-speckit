
## Traceability & Definition of Done *(Full Speckit governance)*

<!--
  Added by the full-speckit-governance preset.
  The Definition of Done is a review list, not a task list: do not number it
  or convert it into checkboxes, so implementation does not treat it as work items.
-->

- Each task names the requirement IDs it satisfies, for example: T012 [US1] Implement login endpoint in src/api/auth.py (FR-001, FR-003)
- Every FR-### in spec.md is covered by at least one task; list intentional gaps here with the reason

### Definition of Done

- All tasks of the delivered user stories are complete
- Tests covering the delivered requirements pass locally and in CI
- Verification and QA evidence is recorded against the acceptance scenarios
- Security findings that block merge are resolved or have an approved exception
- spec.md, plan.md and tasks.md describe the delivered behavior, with no unexplained drift
- The pull request links the source issue and the feature spec
