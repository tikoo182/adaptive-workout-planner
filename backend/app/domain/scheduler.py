from datetime import datetime, time, timedelta

from .schedule_rules import (
    EARLIEST_WORKOUT_START,
    EVENING_START_TIME,
    EVENT_BUFFER_MINUTES,
    LATEST_HIIT_START,
    LATEST_NON_RING_WORKOUT_MORNING_START,
    LATEST_RING_WORKOUT_MORNING_START,
    LATEST_WORKOUT_START,
    WORKOUT_DURATION_MINUTES,
    RESCHEDULE_INTERVAL_MINUTES,
    PLAN_HORIZON_DAYS,
    MAX_CONSECUTIVE_WORKOUT_DAYS,
    ScheduleRules,
)
from .workout_types import (
    WORKOUT_CATEGORIES,
    WORKOUT_VARIANT_ROTATIONS,
    WorkoutType,
    WorkoutVariant,
)
from .planned_workout import PlannedWorkout
from .completed_workout import CompletedWorkout
from .skipped_workout import SkippedWorkout
from .scheduler_state import SchedulerState

# Schedule the next workout in the rotation.
def schedule_next_workout(
    first_candidate_start: datetime,
    previous_workout_type: WorkoutType | None,
    calendar_events: list[tuple[datetime, datetime]],
    other_workouts: list[PlannedWorkout],
    uses_rings: bool = False,
    completed_workouts: list[CompletedWorkout] | None = None,
) -> PlannedWorkout | None:
    workout_type = get_next_workout_type(previous_workout_type)
    variant = get_next_workout_variant(
        workout_type,
        completed_workouts or [],
        [],
    )
    if workout_type == WorkoutType.PUSH and uses_rings:
        variant = WorkoutVariant.PUSH_DIPS
    workout_uses_rings = (
        uses_rings
        or workout_type == WorkoutType.PULL
        or variant == WorkoutVariant.PUSH_DIPS
    )
    other_workout_starts = [workout.starts_at for workout in other_workouts]
    other_workout_starts.extend(
        workout.completed_at for workout in (completed_workouts or [])
    )

    available_start = find_next_available_start_in_plan(
        first_candidate_start,
        workout_type,
        calendar_events,
        other_workout_starts,
        workout_uses_rings,
    )

    if available_start is None:
        return None

    return PlannedWorkout(
        workout_type=workout_type,
        starts_at=available_start,
        uses_rings=workout_uses_rings,
        variant=variant,
    )


# The repeating order used to choose the next workout.
WORKOUT_ROTATION = (
    WorkoutType.HIIT_LEGS,
    WorkoutType.PUSH,
    WorkoutType.RUN,
    WorkoutType.LEGS,
    WorkoutType.HIIT_ABS,
    WorkoutType.PULL,
)

# Count recent sessions across the same rolling window as the plan.
CATEGORY_BALANCE_WINDOW_DAYS = 10


# Move to the next workout in the rotation.
def get_next_workout_type(
    current_workout_type: WorkoutType | str | None = None,
    rotation: tuple[WorkoutType | str, ...] | None = None,
) -> WorkoutType | str:
    workout_rotation = rotation or WORKOUT_ROTATION
    if current_workout_type is None or current_workout_type not in workout_rotation:
        return workout_rotation[0]

    current_position = workout_rotation.index(current_workout_type)
    next_position = (current_position + 1) % len(workout_rotation)
    return workout_rotation[next_position]


def _workout_id(workout_type: WorkoutType | str) -> str:
    return workout_type.value if hasattr(workout_type, "value") else workout_type


def _category_for_workout(
    workout_type: WorkoutType | str,
    category_by_workout: dict[str, str],
) -> str:
    workout_id = _workout_id(workout_type)
    if workout_id in category_by_workout:
        return category_by_workout[workout_id]
    try:
        category = WORKOUT_CATEGORIES.get(WorkoutType(workout_id))
        return category.value if category is not None else "strength"
    except ValueError:
        return "strength"


# Pick the next variation after completed and already planned sessions.
def get_next_workout_variant(
    workout_type: WorkoutType | str,
    completed_workouts: list[CompletedWorkout],
    planned_workouts: list[PlannedWorkout],
    variants_by_workout: dict[str, list[str]] | None = None,
) -> WorkoutVariant | str | None:
    workout_id = workout_type.value if hasattr(workout_type, "value") else workout_type
    configured_rotation = (variants_by_workout or {}).get(workout_id)
    variant_rotation = configured_rotation or WORKOUT_VARIANT_ROTATIONS.get(workout_type)
    if variant_rotation is None:
        return None

    completed_count = sum(
        workout.workout_type == workout_type and workout.variant is not None
        for workout in completed_workouts
    )
    planned_count = sum(
        workout.workout_type == workout_type and workout.variant is not None
        for workout in planned_workouts
    )
    rotation_position = (completed_count + planned_count) % len(variant_rotation)
    selected = variant_rotation[rotation_position]
    try:
        return WorkoutVariant(selected)
    except ValueError:
        return selected


# Balance workout categories first, then prefer less-recently trained muscles.
def get_next_workout_with_muscle_preference(
    current_workout_type: WorkoutType | str | None,
    rotation: tuple[WorkoutType | str, ...],
    completed_workouts: list[CompletedWorkout],
    muscles_by_workout: dict[str, list[str]],
    recovery_days: int,
    candidate_date: datetime,
    category_by_workout: dict[str, str] | None = None,
    planned_workouts: list[PlannedWorkout] | None = None,
    variants_by_workout: dict[str, list[str]] | None = None,
    variant_muscles_by_workout: dict[str, dict[str, list[str]]] | None = None,
    push_uses_rings: bool = False,
    rotation_cursors: dict[str, WorkoutType | str] | None = None,
    global_rotation: tuple[WorkoutType | str, ...] | None = None,
) -> WorkoutType | str:
    category_by_workout = category_by_workout or {}
    planned_workouts = planned_workouts or []
    variants_by_workout = variants_by_workout or {}
    variant_muscles_by_workout = variant_muscles_by_workout or {}
    rotation_cursors = rotation_cursors or {}
    global_rotation = global_rotation or rotation

    category_rotations: dict[str, tuple[WorkoutType | str, ...]] = {}
    for workout_type in rotation:
        category = _category_for_workout(workout_type, category_by_workout)
        category_rotations.setdefault(category, tuple())
        category_rotations[category] += (workout_type,)
    if not category_rotations:
        return get_next_workout_type(current_workout_type, rotation)

    window_start = candidate_date.date() - timedelta(
        days=CATEGORY_BALANCE_WINDOW_DAYS - 1
    )
    category_load = {category: 0.0 for category in category_rotations}

    def add_recent_load(workout_type: WorkoutType | str, workout_date) -> None:
        # Yesterday counts more than an older session in the 10-day window.
        age_days = (candidate_date.date() - workout_date).days
        if 0 <= age_days < CATEGORY_BALANCE_WINDOW_DAYS:
            category = _category_for_workout(workout_type, category_by_workout)
            if category in category_load:
                category_load[category] += CATEGORY_BALANCE_WINDOW_DAYS - age_days

    for workout in completed_workouts:
        if window_start <= workout.completed_at.date() <= candidate_date.date():
            add_recent_load(workout.workout_type, workout.completed_at.date())
    for workout in planned_workouts:
        if (
            window_start <= workout.starts_at.date() <= candidate_date.date()
            and workout.starts_at <= candidate_date
        ):
            add_recent_load(workout.workout_type, workout.starts_at.date())

    category_order = list(category_rotations)
    selected_category = min(
        category_order,
        key=lambda category: (
            category_load[category] / len(category_rotations[category]),
            category_order.index(category),
        ),
    )
    category_rotation = category_rotations[selected_category]
    category_cursor = rotation_cursors.get(selected_category)
    if category_cursor is None and current_workout_type in category_rotation:
        category_cursor = current_workout_type
    elif (
        category_cursor is None
        and current_workout_type in global_rotation
        and current_workout_type not in category_rotation
    ):
        # Preserve the overall rotation when alternating into another category.
        current_index = global_rotation.index(current_workout_type)
        next_in_category = next(
            global_rotation[(current_index + offset) % len(global_rotation)]
            for offset in range(1, len(global_rotation) + 1)
            if global_rotation[(current_index + offset) % len(global_rotation)]
            in category_rotation
        )
        category_cursor = category_rotation[
            (category_rotation.index(next_in_category) - 1) % len(category_rotation)
        ]
    next_type = get_next_workout_type(category_cursor, category_rotation)

    if recovery_days <= 0:
        return next_type

    recent_cutoff = candidate_date.date() - timedelta(days=recovery_days)
    recently_trained = {
        muscle
        for workout in completed_workouts
        if recent_cutoff <= workout.completed_at.date() <= candidate_date.date()
        for muscle in workout.muscles_trained
    }
    if not recently_trained:
        return next_type

    start_index = category_rotation.index(next_type)
    ordered_candidates = category_rotation[start_index:] + category_rotation[:start_index]

    def score(workout_type: WorkoutType | str) -> tuple[int, int]:
        next_variant = get_next_workout_variant(
            workout_type,
            completed_workouts,
            planned_workouts,
            variants_by_workout,
        )
        if workout_type == WorkoutType.PUSH and push_uses_rings:
            next_variant = WorkoutVariant.PUSH_DIPS
        variant_id = next_variant.value if hasattr(next_variant, "value") else next_variant
        workout_id = _workout_id(workout_type)
        candidate_muscles = variant_muscles_by_workout.get(workout_id, {}).get(
            variant_id,
            muscles_by_workout.get(workout_id, []),
        )
        return (
            len(recently_trained.intersection(candidate_muscles)),
            ordered_candidates.index(workout_type),
        )

    return min(ordered_candidates, key=score)


def _alternation_category(workout_type: WorkoutType | str, category_by_workout: dict[str, str]) -> str:
    """Collapse configured workout categories to the cardio/strength alternation."""
    return (
        "cardio"
        if _category_for_workout(workout_type, category_by_workout) == "cardio"
        else "strength"
    )


def _last_training_category(
    candidate_start: datetime,
    completed_workouts: list[CompletedWorkout],
    planned_workouts: list[PlannedWorkout],
    category_by_workout: dict[str, str],
) -> str | None:
    """Return the category of the most recent completed or planned session."""
    sessions: list[tuple[datetime, WorkoutType | str]] = []
    sessions.extend(
        (workout.completed_at, workout.workout_type)
        for workout in completed_workouts
        if workout.completed_at <= candidate_start
    )
    sessions.extend(
        (workout.starts_at, workout.workout_type)
        for workout in planned_workouts
        if workout.starts_at <= candidate_start
    )
    if not sessions:
        return None
    _, workout_type = max(sessions, key=lambda session: session[0])
    return _alternation_category(workout_type, category_by_workout)



# Restore rotation progress from workouts that fulfilled planned slots.
def get_scheduler_state_from_history(
    completed_workouts: list[CompletedWorkout],
    skipped_workouts: list[SkippedWorkout] | None = None,
    category_by_workout: dict[str, str] | None = None,
) -> SchedulerState:
    rotation_cursor = None
    replacement_run_due = False
    rotation_cursors: dict[str, WorkoutType | str] = {}
    category_by_workout = category_by_workout or {}
    history = [
        (workout.completed_at, workout.rotation_type)
        for workout in completed_workouts
        if workout.rotation_type is not None
    ]
    history.extend(
        (workout.skipped_at, workout.rotation_type)
        for workout in (skipped_workouts or [])
    )

    for _, rotation_type in sorted(history, key=lambda item: item[0]):
        rotation_cursor = rotation_type
        category = _category_for_workout(rotation_type, category_by_workout)
        rotation_cursors[category] = rotation_type

        if rotation_type == WorkoutType.RUN:
            replacement_run_due = True
        elif rotation_type == WorkoutType.HIIT_LEGS:
            replacement_run_due = False

    return SchedulerState(
        rotation_cursor=rotation_cursor,
        replacement_run_due=replacement_run_due,
        rotation_cursors=rotation_cursors,
    )





# Check workout times against the planner rules.


# Check the time limits for this workout type.
def is_allowed_start_time(
    start_time: time,
    workout_type: WorkoutType | str,
    uses_rings: bool = False,
    rules: ScheduleRules | None = None,
    is_hiit: bool = False,
    is_strength: bool = False,
) -> bool:
    rules = rules or ScheduleRules()
    if not rules.earliest_workout_start <= start_time <= rules.latest_workout_start:
        return False

    if is_hiit or workout_type in (WorkoutType.HIIT_LEGS, WorkoutType.HIIT_ABS):
        return start_time <= rules.latest_hiit_start

    if uses_rings:
        return (
            start_time <= rules.latest_ring_workout_morning_start
            or start_time >= rules.evening_start_time
        )

    if is_strength or workout_type in (WorkoutType.PUSH, WorkoutType.LEGS):
        return (
            start_time <= rules.latest_non_ring_workout_morning_start
            or start_time >= rules.evening_start_time
        )

    return True


# Check whether a workout overlaps one calendar event.
def overlaps_calendar_event(
    workout_start: datetime,
    calendar_event_start: datetime,
    calendar_event_end: datetime,
    rules: ScheduleRules | None = None,
) -> bool:
    rules = rules or ScheduleRules()
    workout_end = workout_start + timedelta(minutes=rules.workout_duration_minutes)

    return (
        workout_start < calendar_event_end
        and workout_end > calendar_event_start
    )


# Check whether the workout fits around one event and its buffer.
def fits_around_calendar_event(
    workout_start: datetime,
    calendar_event_start: datetime,
    calendar_event_end: datetime,
    rules: ScheduleRules | None = None,
) -> bool:
    rules = rules or ScheduleRules()
    workout_end = workout_start + timedelta(minutes=rules.workout_duration_minutes)

    if overlaps_calendar_event(
        workout_start,
        calendar_event_start,
        calendar_event_end,
        rules,
    ):
        return False

    if calendar_event_start >= workout_end:
        workout_and_buffer_end = workout_end + timedelta(
            minutes=rules.event_buffer_minutes
        )
        return workout_and_buffer_end <= calendar_event_start

    return True


# Check every calendar event against the proposed workout time.
def fits_around_calendar_events(
    workout_start: datetime,
    calendar_events: list[tuple[datetime, datetime]],
    rules: ScheduleRules | None = None,
) -> bool:
    return all(
        fits_around_calendar_event(
            workout_start,
            calendar_event_start,
            calendar_event_end,
            rules,
        )
        for calendar_event_start, calendar_event_end in calendar_events
    )


# Combine the time, calendar, and consecutive-day checks.
def can_schedule_workout(
    workout_start: datetime,
    workout_type: WorkoutType | str,
    calendar_events: list[tuple[datetime, datetime]],
    other_workout_starts: list[datetime],
    uses_rings: bool = False,
    rules: ScheduleRules | None = None,
    is_hiit: bool = False,
    is_strength: bool = False,
) -> bool:
    return (
        is_allowed_start_time(
            workout_start.time(), workout_type, uses_rings, rules,
            is_hiit, is_strength
        )
        and not any(
            existing_start.date() == workout_start.date()
            for existing_start in other_workout_starts
        )
        and fits_around_calendar_events(workout_start, calendar_events, rules)
        and fits_consecutive_workout_day_limit(workout_start, other_workout_starts, rules)
    )


# Find the first valid start time from the candidates for that day.
def find_next_available_start(
    first_candidate_start: datetime,
    workout_type: WorkoutType | str,
    calendar_events: list[tuple[datetime, datetime]],
    other_workout_starts: list[datetime],
    uses_rings: bool = False,
    rules: ScheduleRules | None = None,
    is_hiit: bool = False,
    is_strength: bool = False,
) -> datetime | None:
    rules = rules or ScheduleRules()
    candidate_start = first_candidate_start

    while candidate_start.time() <= rules.latest_workout_start:
        if can_schedule_workout(
            workout_start=candidate_start,
            workout_type=workout_type,
            calendar_events=calendar_events,
            other_workout_starts=other_workout_starts,
            uses_rings=uses_rings,
            rules=rules,
            is_hiit=is_hiit,
            is_strength=is_strength,
        ):
            return candidate_start

        candidate_start += timedelta(minutes=rules.reschedule_interval_minutes)

    return None


# Search each day in the rolling plan for the next available time.
def find_next_available_start_in_plan(
    first_candidate_start: datetime,
    workout_type: WorkoutType | str,
    calendar_events: list[tuple[datetime, datetime]],
    other_workout_starts: list[datetime],
    uses_rings: bool = False,
    rules: ScheduleRules | None = None,
    is_hiit: bool = False,
    is_strength: bool = False,
    prefer_sunday: bool = False,
) -> datetime | None:
    rules = rules or ScheduleRules()
    search_start = first_candidate_start
    plan_end_date = first_candidate_start.date() + timedelta(days=rules.plan_horizon_days)

    if prefer_sunday:
        preferred_day = search_start.date()
        while preferred_day < plan_end_date:
            if (
                preferred_day.weekday() == 6
                and not any(
                    workout_start.date() == preferred_day
                    for workout_start in other_workout_starts
                )
            ):
                sunday_start = (
                    search_start
                    if preferred_day == search_start.date()
                    else datetime.combine(
                        preferred_day,
                        rules.earliest_workout_start,
                    )
                )
                sunday_start = find_next_available_start(
                    sunday_start,
                    workout_type,
                    calendar_events,
                    other_workout_starts,
                    uses_rings,
                    rules,
                    is_hiit,
                    is_strength,
                )
                if sunday_start is not None:
                    return sunday_start
            preferred_day += timedelta(days=1)

    while search_start.date() < plan_end_date:
        available_start = find_next_available_start(
            search_start,
            workout_type,
            calendar_events,
            other_workout_starts,
            uses_rings,
            rules,
            is_hiit,
            is_strength,
        )

        if available_start is not None:
            return available_start

        search_start = (
            search_start.replace(
                hour=rules.earliest_workout_start.hour,
                minute=rules.earliest_workout_start.minute,
                second=0,
                microsecond=0,
            )
            + timedelta(days=1)
        )

    return None


# Check that this workout does not create a long streak.
def fits_consecutive_workout_day_limit(
    candidate_start: datetime,
    other_workout_starts: list[datetime],
    rules: ScheduleRules | None = None,
) -> bool:
    rules = rules or ScheduleRules()
    workout_days = {workout.date() for workout in other_workout_starts}
    candidate_day = candidate_start.date()
    workout_days.add(candidate_day)

    consecutive_days = 1

    day_before = candidate_day - timedelta(days=1)
    while day_before in workout_days:
        consecutive_days += 1
        day_before -= timedelta(days=1)

    day_after = candidate_day + timedelta(days=1)
    while day_after in workout_days:
        consecutive_days += 1
        day_after += timedelta(days=1)

    return consecutive_days <= rules.max_consecutive_workout_days


# Keep the original list-returning interface for existing callers.
def build_rolling_plan(
    first_candidate_start: datetime,
    calendar_events: list[tuple[datetime, datetime]],
    existing_workouts: list[PlannedWorkout],
    previous_workout_type: WorkoutType | None = None,
    push_uses_rings: bool = False,
    completed_workouts: list[CompletedWorkout] | None = None,
    rules: ScheduleRules | None = None,
    workout_rotation: tuple[WorkoutType | str, ...] | None = None,
    muscles_by_workout: dict[str, list[str]] | None = None,
    muscle_recovery_days: int = 1,
    variants_by_workout: dict[str, list[str]] | None = None,
    category_by_workout: dict[str, str] | None = None,
    variant_muscles_by_workout: dict[str, dict[str, list[str]]] | None = None,
    uses_rings_by_workout: dict[str, bool] | None = None,
    hiit_by_workout: dict[str, bool] | None = None,
    strength_by_workout: dict[str, bool] | None = None,
    variant_uses_rings_by_workout: dict[str, dict[str, bool]] | None = None,
) -> list[PlannedWorkout]:
    planned_workouts, _ = build_rolling_plan_with_state(
        first_candidate_start=first_candidate_start,
        calendar_events=calendar_events,
        existing_workouts=existing_workouts,
        state=SchedulerState(rotation_cursor=previous_workout_type),
        push_uses_rings=push_uses_rings,
        completed_workouts=completed_workouts,
        rules=rules,
        workout_rotation=workout_rotation,
        muscles_by_workout=muscles_by_workout,
        muscle_recovery_days=muscle_recovery_days,
        variants_by_workout=variants_by_workout,
        category_by_workout=category_by_workout,
        variant_muscles_by_workout=variant_muscles_by_workout,
        uses_rings_by_workout=uses_rings_by_workout,
        variant_uses_rings_by_workout=variant_uses_rings_by_workout,
        hiit_by_workout=hiit_by_workout,
        strength_by_workout=strength_by_workout,
    )
    return planned_workouts


# Build a plan and return the state needed to continue it later.
def build_rolling_plan_with_state(
    first_candidate_start: datetime,
    calendar_events: list[tuple[datetime, datetime]],
    existing_workouts: list[PlannedWorkout],
    state: SchedulerState = SchedulerState(),
    push_uses_rings: bool = False,
    completed_workouts: list[CompletedWorkout] | None = None,
    skipped_workouts: list[SkippedWorkout] | None = None,
    rules: ScheduleRules | None = None,
    workout_rotation: tuple[WorkoutType | str, ...] | None = None,
    muscles_by_workout: dict[str, list[str]] | None = None,
    muscle_recovery_days: int = 1,
    variants_by_workout: dict[str, list[str]] | None = None,
    category_by_workout: dict[str, str] | None = None,
    variant_muscles_by_workout: dict[str, dict[str, list[str]]] | None = None,
    uses_rings_by_workout: dict[str, bool] | None = None,
    hiit_by_workout: dict[str, bool] | None = None,
    strength_by_workout: dict[str, bool] | None = None,
    variant_uses_rings_by_workout: dict[str, dict[str, bool]] | None = None,
) -> tuple[list[PlannedWorkout], SchedulerState]:
    rules = rules or ScheduleRules()
    workout_rotation = workout_rotation or WORKOUT_ROTATION
    muscles_by_workout = muscles_by_workout or {}
    variants_by_workout = variants_by_workout or {}
    category_by_workout = category_by_workout or {}
    variant_muscles_by_workout = variant_muscles_by_workout or {}
    uses_rings_by_workout = uses_rings_by_workout or {}
    variant_uses_rings_by_workout = variant_uses_rings_by_workout or {}
    hiit_by_workout = hiit_by_workout or {}
    strength_by_workout = strength_by_workout or {}
    plan_end_date = (
        first_candidate_start.date() + timedelta(days=rules.plan_horizon_days)
    )
    planned_workouts: list[PlannedWorkout] = []
    workouts_to_check = list(existing_workouts)
    completed_workouts = completed_workouts or []
    skipped_workouts = sorted(skipped_workouts or [], key=lambda item: item.skipped_at)
    candidate_start = first_candidate_start
    rotation_cursor = state.rotation_cursor
    replacement_run_due = state.replacement_run_due
    rotation_cursors = dict(state.rotation_cursors)
    if rotation_cursor is not None and not rotation_cursors:
        legacy_category = _category_for_workout(rotation_cursor, category_by_workout)
        rotation_cursors[legacy_category] = rotation_cursor

    while candidate_start.date() < plan_end_date:
        skipped_today = next(
            (
                item
                for item in skipped_workouts
                if item.skipped_at.date() == candidate_start.date()
            ),
            None,
        )
        if skipped_today is not None:
            rotation_cursor = skipped_today.rotation_type
            skipped_category = _category_for_workout(
                skipped_today.rotation_type,
                category_by_workout,
            )
            rotation_cursors[skipped_category] = skipped_today.rotation_type
            if rotation_cursor == WorkoutType.RUN:
                replacement_run_due = True
            elif rotation_cursor == WorkoutType.HIIT_LEGS:
                replacement_run_due = False
            skipped_workouts.remove(skipped_today)
            candidate_start = skipped_today.skipped_at.replace(
                hour=rules.earliest_workout_start.hour,
                minute=rules.earliest_workout_start.minute,
                second=0,
                microsecond=0,
            ) + timedelta(days=1)
            continue

        last_category = _last_training_category(
            candidate_start,
            completed_workouts,
            workouts_to_check,
            category_by_workout,
        )
        if last_category is None and rotation_cursor is not None:
            last_category = _alternation_category(
                rotation_cursor,
                category_by_workout,
            )
        eligible_rotation = workout_rotation
        if last_category is not None:
            alternate_category = (
                "strength" if last_category == "cardio" else "cardio"
            )
            alternate_rotation = tuple(
                item
                for item in workout_rotation
                if _alternation_category(item, category_by_workout)
                == alternate_category
            )
            if alternate_rotation:
                eligible_rotation = alternate_rotation
            else:
                # If no opposite-category workout is configured, keep this day open.
                candidate_start = candidate_start.replace(
                    hour=rules.earliest_workout_start.hour,
                    minute=rules.earliest_workout_start.minute,
                    second=0,
                    microsecond=0,
                ) + timedelta(days=1)
                continue

        rotation_type = get_next_workout_with_muscle_preference(
            rotation_cursor,
            eligible_rotation,
            completed_workouts,
            muscles_by_workout,
            muscle_recovery_days,
            candidate_start,
            category_by_workout,
            workouts_to_check,
            variants_by_workout,
            variant_muscles_by_workout,
            push_uses_rings,
            rotation_cursors,
            workout_rotation,
        )
        is_replacement_run = (
            rotation_type == WorkoutType.HIIT_LEGS
            and replacement_run_due
        )
        scheduled_type = (
            WorkoutType.RUN if is_replacement_run else rotation_type
        )
        variant = get_next_workout_variant(
            scheduled_type,
            completed_workouts,
            workouts_to_check,
            variants_by_workout,
        )
        if scheduled_type == WorkoutType.PUSH and push_uses_rings:
            variant = WorkoutVariant.PUSH_DIPS
        scheduled_type_id = scheduled_type.value if hasattr(scheduled_type, "value") else scheduled_type
        variant_id = variant.value if hasattr(variant, "value") else variant
        default_uses_rings = uses_rings_by_workout.get(
            scheduled_type_id, scheduled_type == WorkoutType.PULL
        )
        workout_uses_rings = variant_uses_rings_by_workout.get(
            scheduled_type_id, {}
        ).get(variant_id, default_uses_rings)
        if scheduled_type == WorkoutType.PUSH and push_uses_rings:
            workout_uses_rings = True

        other_workout_starts = [
            workout.starts_at for workout in workouts_to_check
        ]
        other_workout_starts.extend(
            workout.completed_at for workout in completed_workouts
        )
        available_start = find_next_available_start_in_plan(
            candidate_start,
            scheduled_type,
            calendar_events,
            other_workout_starts,
            workout_uses_rings,
            rules,
            hiit_by_workout.get(scheduled_type_id, False),
            strength_by_workout.get(scheduled_type_id, False),
            rules.prefer_sunday_runs and scheduled_type == WorkoutType.RUN,
        )

        if available_start is None or available_start.date() >= plan_end_date:
            break

        skipped_before_available = next(
            (
                item
                for item in skipped_workouts
                if candidate_start.date() < item.skipped_at.date() <= available_start.date()
            ),
            None,
        )
        if skipped_before_available is not None:
            rotation_cursor = skipped_before_available.rotation_type
            skipped_category = _category_for_workout(
                skipped_before_available.rotation_type,
                category_by_workout,
            )
            rotation_cursors[skipped_category] = skipped_before_available.rotation_type
            if rotation_cursor == WorkoutType.RUN:
                replacement_run_due = True
            elif rotation_cursor == WorkoutType.HIIT_LEGS:
                replacement_run_due = False
            skipped_workouts.remove(skipped_before_available)
            candidate_start = skipped_before_available.skipped_at.replace(
                hour=rules.earliest_workout_start.hour,
                minute=rules.earliest_workout_start.minute,
                second=0,
                microsecond=0,
            ) + timedelta(days=1)
            continue

        # If this workout moves to another day, use today's free time for the next rotation item.
        fallback_rotation_type: WorkoutType | str | None = None
        fallback_replacement_run_due = replacement_run_due
        if (
            len(workout_rotation) > 1
            and available_start.date() > candidate_start.date()
            and not any(
                workout.starts_at.date() == candidate_start.date()
                for workout in workouts_to_check
            )
        ):
            current_category = _category_for_workout(
                rotation_type,
                category_by_workout,
            )
            category_rotation = tuple(
                item
                for item in workout_rotation
                if _category_for_workout(item, category_by_workout)
                == current_category
            )
            next_rotation_type = get_next_workout_type(
                rotation_type,
                category_rotation,
            )
            replacement_run_due_after_current = replacement_run_due
            if is_replacement_run:
                replacement_run_due_after_current = False
            elif rotation_type == WorkoutType.RUN:
                replacement_run_due_after_current = True

            fallback_is_replacement_run = (
                next_rotation_type == WorkoutType.HIIT_LEGS
                and replacement_run_due_after_current
            )
            fallback_scheduled_type = (
                WorkoutType.RUN
                if fallback_is_replacement_run
                else next_rotation_type
            )
            fallback_variant = get_next_workout_variant(
                fallback_scheduled_type,
                completed_workouts,
                workouts_to_check,
                variants_by_workout,
            )
            if (
                fallback_scheduled_type == WorkoutType.PUSH
                and push_uses_rings
            ):
                fallback_variant = WorkoutVariant.PUSH_DIPS

            fallback_type_id = (
                fallback_scheduled_type.value
                if hasattr(fallback_scheduled_type, "value")
                else fallback_scheduled_type
            )
            fallback_variant_id = (
                fallback_variant.value
                if hasattr(fallback_variant, "value")
                else fallback_variant
            )
            fallback_uses_rings = variant_uses_rings_by_workout.get(
                fallback_type_id,
                {},
            ).get(
                fallback_variant_id,
                uses_rings_by_workout.get(
                    fallback_type_id,
                    fallback_scheduled_type == WorkoutType.PULL,
                ),
            )
            if fallback_scheduled_type == WorkoutType.PUSH and push_uses_rings:
                fallback_uses_rings = True
            if (
                rules.prefer_sunday_runs
                and fallback_scheduled_type == WorkoutType.RUN
            ):
                fallback_start = find_next_available_start_in_plan(
                    candidate_start,
                    fallback_scheduled_type,
                    calendar_events,
                    other_workout_starts,
                    fallback_uses_rings,
                    rules,
                    hiit_by_workout.get(fallback_type_id, False),
                    strength_by_workout.get(fallback_type_id, False),
                    prefer_sunday=True,
                )
            else:
                fallback_start = find_next_available_start(
                    candidate_start,
                    fallback_scheduled_type,
                    calendar_events,
                    other_workout_starts,
                    fallback_uses_rings,
                    rules,
                    hiit_by_workout.get(fallback_type_id, False),
                    strength_by_workout.get(fallback_type_id, False),
                )

            if (
                fallback_start is not None
                and fallback_start.date() == candidate_start.date()
            ):
                fallback_workout = PlannedWorkout(
                    workout_type=fallback_scheduled_type,
                    starts_at=fallback_start,
                    uses_rings=fallback_uses_rings,
                    variant=fallback_variant,
                    rotation_type=next_rotation_type,
                    duration_minutes=rules.workout_duration_minutes,
                )
                planned_workouts.append(fallback_workout)
                workouts_to_check.append(fallback_workout)
                fallback_rotation_type = next_rotation_type
                rotation_cursors[current_category] = next_rotation_type
                fallback_replacement_run_due = replacement_run_due_after_current
                if fallback_is_replacement_run:
                    fallback_replacement_run_due = False
                elif next_rotation_type == WorkoutType.RUN:
                    fallback_replacement_run_due = True

        if any(
            workout.starts_at.date() == available_start.date()
            for workout in workouts_to_check
        ):
            candidate_start = available_start.replace(
                hour=rules.earliest_workout_start.hour,
                minute=rules.earliest_workout_start.minute,
                second=0,
                microsecond=0,
            ) + timedelta(days=1)
            continue

        workout = PlannedWorkout(
            workout_type=scheduled_type,
            starts_at=available_start,
            uses_rings=workout_uses_rings,
            variant=variant,
            rotation_type=rotation_type,
            duration_minutes=rules.workout_duration_minutes,
        )
        planned_workouts.append(workout)
        workouts_to_check.append(workout)

        if fallback_rotation_type is not None:
            rotation_cursor = fallback_rotation_type
            replacement_run_due = fallback_replacement_run_due
        else:
            if is_replacement_run:
                replacement_run_due = False
            elif rotation_type == WorkoutType.RUN:
                replacement_run_due = True

            rotation_cursor = rotation_type
            rotation_category = _category_for_workout(
                rotation_type,
                category_by_workout,
            )
            rotation_cursors[rotation_category] = rotation_type
        keep_searching_before_preferred_run = (
            rules.prefer_sunday_runs
            and scheduled_type == WorkoutType.RUN
            and available_start.weekday() == 6
            and available_start.date() > candidate_start.date()
        )
        next_search_day = (
            candidate_start.date() + timedelta(days=1)
            if keep_searching_before_preferred_run
            else available_start.date() + timedelta(days=1)
        )
        candidate_start = available_start.replace(
            hour=rules.earliest_workout_start.hour,
            minute=rules.earliest_workout_start.minute,
            second=0,
            microsecond=0,
        ).replace(
            year=next_search_day.year,
            month=next_search_day.month,
            day=next_search_day.day,
        )

    updated_state = SchedulerState(
        rotation_cursor=rotation_cursor,
        replacement_run_due=replacement_run_due,
        rotation_cursors=rotation_cursors,
    )
    return planned_workouts, updated_state
