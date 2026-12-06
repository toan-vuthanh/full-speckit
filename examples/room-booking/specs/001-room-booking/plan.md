# Implementation Plan: Meeting Room Booking

**Branch**: `001-room-booking` | **Date**: 2026-12-06 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/001-room-booking/spec.md`

## Summary

A small command-line tool, `python -m booking`, with three commands: `book`, `list` and `cancel`. Business rules live in a pure function module so they can be tested without I/O; a service applies them against bookings loaded from a JSON file.

## Technical Context

**Language/Version**: Python 3.8+

**Primary Dependencies**: None (standard library only: `argparse`, `dataclasses`, `datetime`, `json`, `uuid`)

**Storage**: One JSON file, `bookings.json` by default, overridable with `--data` or `BOOKING_DATA`

**Testing**: `unittest` (standard library)

**Target Platform**: Windows, macOS, Linux terminals

**Project Type**: CLI and library

**Performance Goals**: A command completes in well under 1 second for 10,000 bookings (SC-001 allows 5 seconds)

**Constraints**: Works offline; no third-party packages, so it installs on locked-down machines

**Scale/Scope**: One office, tens of rooms, a few thousand bookings a year

## Constitution Check

- Simplicity: one package, no framework, no database server. Pass.
- Test-first: rule and service tests are written before their implementation (tasks T005-T006, T010). Pass.
- Traceability: every task and test names its FR-### IDs. Pass.

## Project Structure

### Documentation (this feature)

```text
specs/001-room-booking/
├── spec.md
├── plan.md            # this file
├── research.md
├── data-model.md
├── contracts/cli.md
└── tasks.md
```

### Source Code (repository root)

```text
src/booking/
├── __init__.py
├── __main__.py        # python -m booking
├── models.py          # Booking dataclass, parsing
├── rules.py           # pure validation: slot rules, overlap
├── store.py           # JSON persistence
├── service.py         # book / list_day / cancel
└── cli.py             # argparse front end

tests/
├── test_rules.py
├── test_store.py
├── test_service.py
└── test_cli.py
```

**Structure Decision**: Single project. `src/` layout keeps tests honest about imports (`PYTHONPATH=src`).

## Complexity Tracking

No violations to justify.

## Governance Gates *(Full Speckit governance)*

### Requirement Coverage

| Requirement | Design element (component, contract, data model) | Notes |
|-------------|--------------------------------------------------|-------|
| FR-001 | `service.BookingService.book`, `cli book`, [contracts/cli.md](contracts/cli.md) | Returns an 8-character booking ID |
| FR-002 | `rules.overlaps`, `service.BookingService.book` | Half-open intervals: touching slots are allowed |
| FR-003 | `rules.check_slot` | Working hours and 4-hour cap are constants in `rules.py` |
| FR-004 | `service.BookingService.list_day`, `cli list` | Sorted by start |
| FR-005 | `service.BookingService.cancel`, `cli cancel` | Organizer match is case-insensitive |
| FR-006 | `store.JsonStore`, [data-model.md](data-model.md) | Atomic write: temp file then rename |

### Planning Quality Gates

- [x] Every FR-### in spec.md maps to at least one design element above
- [x] Security impact is reviewed: no authentication by design (see spec Assumptions); the data file holds names only; writes are atomic so a crash cannot corrupt it
- [x] Each user story has a test strategy: unit tests for rules and store, service tests per scenario, an end-to-end CLI test
- [x] Constitution Check passes, or each violation is justified in Complexity Tracking
