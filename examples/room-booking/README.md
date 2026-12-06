# Example: Meeting Room Booking

A small, complete feature delivered with the Full Speckit flow, so you can see every
artifact the flow produces and check them with the same tools your projects get.

| Stage | Artifact | Checked by |
|---|---|---|
| specify | [spec.md](specs/001-room-booking/spec.md): 2 user stories, FR-001..FR-006, SC-001..SC-002, Definition of Ready | `check_artifacts.py spec`, gate `review-spec` |
| plan | [plan.md](specs/001-room-booking/plan.md), [research.md](specs/001-room-booking/research.md), [data-model.md](specs/001-room-booking/data-model.md), [contracts/cli.md](specs/001-room-booking/contracts/cli.md) | `check_artifacts.py plan`, gate `review-plan` |
| tasks | [tasks.md](specs/001-room-booking/tasks.md): T001..T015, each naming its FR IDs | `check_artifacts.py tasks`, gate `review-tasks` |
| implement | [src/booking/](src/booking/), [tests/](tests/) (20 tests, each naming `001:FR-###`) | `check_artifacts.py implement`, `trace.py check --strict` |

The artifacts were written by an AI agent following the Full Speckit flow and reviewed at each gate.
They are kept small on purpose: one CLI, standard library only, Python 3.8+.

## Run it

```bash
cd examples/room-booking
PYTHONPATH=src python3 -m booking --data /tmp/bookings.json book --room Hanoi --organizer An \
  --start 2026-12-07T09:00 --end 2026-12-07T10:00
PYTHONPATH=src python3 -m booking --data /tmp/bookings.json list --room Hanoi --date 2026-12-07
PYTHONPATH=src:tests python3 -m unittest discover -s tests
```

On Windows PowerShell, set `$env:PYTHONPATH = "src;tests"` and use `py -3`.

## Replay the whole flow

From the starter root, [`examples/run-demo.sh`](../run-demo.sh) copies this folder to a temporary
git repository and:

1. installs the starter offline (`install.sh --offline`, profile `full-governed`, Claude Code);
2. replays the delivery as commits, stage by stage (`.demo/commits.tsv`), running the workflow's
   artifact check after each agent stage and showing where each review gate pauses;
3. runs the tests, then `trace.py check --strict`, `trace.py build` and `trace.py evidence`;
4. adds a requirement without a task and shows `trace.py check` blocking it.

```bash
bash examples/run-demo.sh            # keeps the demo project and prints its path
bash examples/run-demo.sh --online   # same, but installs online (clones doctor/orchestrator too)
```

In a real project the agent stages run through the gated workflow instead of a replay:

```bash
python3 .specify/harness/run_workflow.py run "Staff need to book meeting rooms ..."
python3 .specify/harness/run_workflow.py resume <run-id> --approve review-spec
```
