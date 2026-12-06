# Feature Specification: Meeting Room Booking

**Feature Branch**: `001-room-booking`

**Created**: 2026-12-06

**Status**: Approved

**Input**: User description: "Staff need to book meeting rooms from the terminal without double bookings. They should be able to see a room's schedule for a day and cancel their own bookings."

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Book a room (Priority: P1)

A staff member books a meeting room for a time slot. The system refuses the booking when the room is already taken or the slot breaks the office rules, and explains why.

**Why this priority**: Booking without conflicts is the whole point of the tool; nothing else is useful without it.

**Independent Test**: Book a free slot, then try an overlapping slot for the same room; the first succeeds and the second is rejected with a reason.

**Acceptance Scenarios**:

1. **Given** room "Hanoi" is free on 2026-12-07 from 09:00 to 10:00, **When** An books it, **Then** the booking is saved and An receives a booking ID.
2. **Given** An booked "Hanoi" from 09:00 to 10:00, **When** Binh asks for "Hanoi" from 09:30 to 10:30, **Then** the request is rejected because it overlaps An's booking.
3. **Given** any room, **When** someone asks for 17:00 to 19:00, **Then** the request is rejected because it ends after working hours.
4. **Given** a saved booking, **When** the tool is restarted, **Then** the booking is still there.

---

### User Story 2 - See and cancel bookings (Priority: P2)

A staff member lists a room's bookings for a day and cancels a booking they made.

**Why this priority**: Useful once booking works; people can live without it for a first release.

**Independent Test**: Create two bookings, list the day and check the order, cancel one as its organizer, then try to cancel the other as someone else.

**Acceptance Scenarios**:

1. **Given** bookings at 14:00 and 09:00 in "Hanoi" on 2026-12-07, **When** someone lists that day, **Then** both are shown, 09:00 first.
2. **Given** An's booking, **When** An cancels it, **Then** it disappears from the list.
3. **Given** An's booking, **When** Binh tries to cancel it, **Then** the request is rejected and the booking stays.

### Edge Cases

- A booking that ends exactly when another starts (10:00-11:00 after 09:00-10:00) is not a conflict.
- Bookings in different rooms never conflict.
- Cancelling an unknown booking ID is reported as "not found".
- A missing data file means "no bookings yet", not an error.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: System MUST let a user book a room for a time slot, given the room, the organizer, a start and an end, and return a booking ID.
- **FR-002**: System MUST reject a booking that overlaps an existing booking of the same room; touching slots do not overlap.
- **FR-003**: System MUST reject a slot that ends at or before its start, falls outside 08:00-18:00 on one day, or lasts more than 4 hours.
- **FR-004**: System MUST list the bookings of a room for a given day, ordered by start time.
- **FR-005**: System MUST let the organizer cancel their own booking and MUST reject cancellation by anyone else.
- **FR-006**: System MUST persist bookings to a local JSON file so that they survive a restart.

### Key Entities

- **Booking**: ID, room, organizer, start, end. Belongs to one room; never overlaps another booking of that room.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: A staff member books a free room with one command, in under 5 seconds end to end.
- **SC-002**: 100% of overlapping or out-of-rule requests in the acceptance tests are rejected with a reason.

## Assumptions

- One office, one time zone; times are local and entered as `YYYY-MM-DDTHH:MM`.
- The organizer name is trusted (no authentication in this release); the tool runs on a shared machine.
- Rooms are free-text names; there is no room catalogue yet.

## Traceability & Readiness *(Full Speckit governance)*

### Requirement Traceability

| Requirement | Source (issue or request) | Acceptance scenario | Verified by |
|-------------|---------------------------|---------------------|-------------|
| FR-001 | Facilities request "room booking v1" | US1, scenario 1 | `tests/test_service.py`, `tests/test_cli.py` |
| FR-002 | Facilities request "room booking v1" | US1, scenario 2 | `tests/test_rules.py`, `tests/test_service.py` |
| FR-003 | Office rules (working hours, 4-hour cap) | US1, scenario 3 | `tests/test_rules.py` |
| FR-004 | Facilities request "room booking v1" | US2, scenario 1 | `tests/test_service.py`, `tests/test_cli.py` |
| FR-005 | Facilities request "room booking v1" | US2, scenarios 2-3 | `tests/test_service.py`, `tests/test_cli.py` |
| FR-006 | Facilities request "room booking v1" | US1, scenario 4 | `tests/test_store.py`, `tests/test_service.py` |

### Definition of Ready

- [x] Every functional requirement has a stable ID (FR-###) and at least one acceptance scenario
- [x] Success criteria are measurable and technology-agnostic
- [x] No [NEEDS CLARIFICATION] markers remain, or each one has an owner and a due date
- [x] Scope, out-of-scope items and assumptions are agreed with the requester
- [x] The source issue or request is linked when one exists
