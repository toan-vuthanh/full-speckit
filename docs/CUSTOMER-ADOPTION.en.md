# Adopting Full Speckit on customer projects

**English** | [Tiếng Việt](CUSTOMER-ADOPTION.md)

## Onboarding checklist

1. Identify the repository, the branch strategy, the coding agents allowed and the sensitive data areas.
2. Choose a profile; `full-governed` is the baseline, then reduce extensions if the customer's process calls for something simpler.
3. Settle the ticket source: Jira, GitHub Issues or another system.
4. Settle the issue hierarchy and field mapping with the Jira admin before creating issues automatically.
5. Create a constitution with the coding standard, test policy, security policy, Definition of Ready and Definition of Done.
6. For brownfield, capture a build/test/coverage baseline before making changes.
7. Run a small pilot feature and measure lead time, token usage and number of findings.
8. Review the pilot with the customer, and only then turn on automatic hooks for the whole team.

## Profile rules

- No Jira: choose `new-project`/`brownfield-maintenance`, or remove `jira` from an internal profile.
- Support tickets: choose `jira-support`; use TinySpec for small changes and Bugfix for incidents/defects.
- Multiple teams or multiple features in parallel: keep `roadmap`, `scope`, `orchestrator`, `refine`.
- Regulated or internet-facing systems: always keep `security-review`, `verify`, `qa`, `ci-guard`.

## Safe customization

Fork the bundle into an internal tooling repository and update profiles, templates and hook policy in one place. Do not modify third-party extensions directly unless there is a clear rebase/upstream process. Every change to `extensions.lock.json` needs a pull request, a license/security review and a pilot run before release.

