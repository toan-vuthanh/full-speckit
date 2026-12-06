# Tasks: Meeting Room Booking

**Input**: Design documents from `/specs/001-room-booking/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/cli.md

**Tests**: Requested by the constitution (test-first). Each test names the requirement it verifies as `001:FR-###`.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no dependencies)
- **[Story]**: user story the task belongs to

## Phase 1: Setup (Shared Infrastructure)

- [x] T001 Create project structure `src/booking/` and `tests/` per plan.md
- [x] T002 [P] Add `README.md` with run and test instructions

## Phase 2: Foundational (Blocking Prerequisites)

- [x] T003 Booking dataclass with parsing and serialization in `src/booking/models.py` (FR-001)
- [x] T004 [P] Atomic JSON store in `src/booking/store.py` (FR-006)

**Checkpoint**: model and store ready; user stories can start.

## Phase 3: User Story 1 - Book a room (Priority: P1) 🎯 MVP

### Tests for User Story 1

- [x] T005 [P] [US1] Slot rule and overlap tests in `tests/test_rules.py` (FR-002, FR-003)
- [x] T006 [P] [US1] Booking and persistence tests in `tests/test_service.py` and `tests/test_store.py` (FR-001, FR-002, FR-006)

### Implementation for User Story 1

- [x] T007 [US1] Slot rules and overlap check in `src/booking/rules.py` (FR-002, FR-003)
- [x] T008 [US1] `BookingService.book` in `src/booking/service.py` (FR-001, FR-002, FR-006)
- [x] T009 [US1] `book` command in `src/booking/cli.py` and `src/booking/__main__.py` (FR-001)

**Checkpoint**: User Story 1 works on its own (MVP).

## Phase 4: User Story 2 - See and cancel bookings (Priority: P2)

### Tests for User Story 2

- [x] T010 [P] [US2] List and cancel tests in `tests/test_service.py` (FR-004, FR-005)

### Implementation for User Story 2

- [x] T011 [US2] `BookingService.list_day` in `src/booking/service.py` (FR-004)
- [x] T012 [US2] `BookingService.cancel` with organizer check in `src/booking/service.py` (FR-005)
- [x] T013 [US2] `list` and `cancel` commands in `src/booking/cli.py` (FR-004, FR-005)

## Phase 5: Polish & Cross-Cutting Concerns

- [x] T014 [P] End-to-end CLI test in `tests/test_cli.py` (FR-001, FR-004, FR-005)
- [x] T015 Update `README.md` quickstart with the CLI contract

## Dependencies & Execution Order

- Setup → Foundational → US1 → US2 → Polish. US2 needs the service from T008.
- Within a story, tests (T005-T006, T010) are written first and must fail before implementation.

## Implementation Strategy

MVP first: ship after Phase 3 if needed; US2 is an increment on the same service.

## Traceability & Definition of Done *(Full Speckit governance)*

- Each task names the requirement IDs it satisfies, for example: T008 [US1] `BookingService.book` (FR-001, FR-002, FR-006)
- Every FR-### in spec.md is covered by at least one task; no intentional gaps

### Definition of Done

- All tasks of the delivered user stories are complete
- Tests covering the delivered requirements pass locally and in CI
- Verification and QA evidence is recorded against the acceptance scenarios
- Security findings that block merge are resolved or have an approved exception
- spec.md, plan.md and tasks.md describe the delivered behavior, with no unexplained drift
- The pull request links the source issue and the feature spec
