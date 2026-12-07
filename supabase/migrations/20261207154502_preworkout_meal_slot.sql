-- A fifth meal slot: preworkout, before breakfast (spec §4, §5.6).
--
-- The slot set was constrained inline when the table was created, in
-- 20260827190300_planning.sql. That migration has been applied, so it is
-- history and is not edited — `db push` skips a version it has already run,
-- which is how a change can be green locally three different ways and never
-- reach the phones at all (non-negotiable 8).
--
-- Additive, and deliberately so: this *widens* the set. An older build that
-- has never heard of 'preworkout' writes none, so relaxing the constraint
-- cannot break it, and this can therefore reach prod a release before the
-- build that uses it (non-negotiable 9). The reverse order would strand every
-- preworkout write in the outbox, retrying behind a check violation, with the
-- meal visible on one phone only.

alter table public.meal_plan_entries
  drop constraint meal_plan_entries_meal_slot_check;

alter table public.meal_plan_entries
  add constraint meal_plan_entries_meal_slot_check
  check (
    meal_slot in ('preworkout', 'breakfast', 'lunch', 'dinner', 'snack')
  );
