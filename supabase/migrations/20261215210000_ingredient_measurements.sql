-- Reviewed measurements: what a cup of this food, in this form, weighs.
--
-- The gap this closes: a food knew its nutrition per 100 g and a recipe said
-- "2 cups", and nothing could hold the sentence in between. Four of seven
-- lines in a reported salad came back unconvertible and dropped out of the
-- total, silently.
--
-- Its own table on purpose. Not a column on foods, because an ingredient can
-- have exactly the right food behind it and still not know what two cups of
-- it weigh — food identity and measurement are two questions, and conflating
-- them is what would force a cook to invent a duplicate food to record a
-- weight. Not a column on recipe_ingredients either, because the same answer
-- can be remembered for the whole household.
--
-- One table carries both scopes, because they are the same fact told at
-- different ranges. Two tables could disagree about the same food and form
-- with nothing to say which won.

create table if not exists public.ingredient_measurements (
  id uuid primary key default gen_random_uuid(),
  household_id uuid not null
    references public.households (id) on delete cascade,

  -- Set together for a recipe-scoped answer, both null for a household rule.
  --
  -- No foreign key to recipes. A measurement outlives the editing session
  -- that produced it and may arrive from the other phone before the recipe
  -- does; a cascade here would make sync order load-bearing, and an arriving
  -- row would be refused for a recipe that is merely late.
  recipe_id uuid,

  -- The line, by its own id, never its position. Sections get reordered and a
  -- measurement travelling by index lands on its neighbour.
  ingredient_id uuid,

  -- The food the decision was made against, so it can be invalidated. A
  -- weight reviewed for iceberg must not go on applying to romaine.
  food_id uuid not null
    references public.foods (id) on delete cascade,

  -- The line's own preparation wording at the time, so editing "chopped" to
  -- "shredded" reopens the question instead of carrying a stale answer.
  against_preparation text,

  -- The documented portion, stored the way every other quantity here is.
  portion_canonical double precision not null,
  portion_kind text not null,
  portion_unit text,

  -- What that portion weighs. Never pre-divided to a per-unit rate: a
  -- half-cup row stays a half-cup row, because dividing early rounds once on
  -- the way in and multiplies that rounding back up on the way out.
  grams double precision not null,

  -- The form, and the state that changes the answer: shelled, drained,
  -- packed. A cup of shredded iceberg is 72 g where a cup of chopped is 57 g.
  preparation text,
  basis text not null default 'unspecified',

  -- Where it came from, precisely enough to go back and check. A figure with
  -- no provenance cannot be reviewed, cannot be rechecked when the dataset
  -- moves, and cannot be told apart from a guess.
  source_kind text not null,
  source_locator text,
  source_version text,
  source_display_name text,

  -- Whether this reads as an estimate wherever it is shown.
  is_approximate boolean not null default false,

  reviewed_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),

  -- Soft-deleted like the other record tables a user can delete from: a
  -- forgotten measurement has to travel to the other phone, and an absence
  -- cannot (spec §7.2).
  is_deleted boolean not null default false,

  -- A row answers for one line or for the household, never half of each.
  constraint ingredient_measurements_scope_whole
    check ((recipe_id is null) = (ingredient_id is null)),

  -- A zero or negative weight is a broken row, not a light one, and a zero
  -- portion cannot be scaled from. Both divide by zero downstream or report a
  -- confident zero, which is the one failure this whole area exists to stop.
  constraint ingredient_measurements_grams_positive check (grams > 0),
  constraint ingredient_measurements_portion_positive
    check (portion_canonical > 0)
);

-- One answer per line, and one household rule per food and form.
--
-- Partial uniques rather than one key over nullable columns: in Postgres
-- nulls are distinct, so a plain unique over (household_id, food_id,
-- preparation) would happily admit the same household rule twice.
create unique index if not exists ingredient_measurements_one_per_line
  on public.ingredient_measurements (household_id, recipe_id, ingredient_id)
  where recipe_id is not null and not is_deleted;

create unique index if not exists ingredient_measurements_one_household_rule
  on public.ingredient_measurements
    (household_id, food_id, coalesce(preparation, ''), basis)
  where recipe_id is null and not is_deleted;

create index if not exists ingredient_measurements_by_recipe
  on public.ingredient_measurements (household_id, recipe_id)
  where recipe_id is not null;

create trigger ingredient_measurements_touch_updated_at
  before update on public.ingredient_measurements
  for each row execute function public.touch_updated_at();

-- Rule 2: RLS enabled with its policies in the same change that creates the
-- table, never "policies later". Because the client ships a publishable key,
-- this is the security boundary rather than a second line of defence.
--
-- Household-scoped, not user-scoped: a measurement is a fact about what the
-- household cooks with, and both phones must see the same answer or the same
-- recipe reads differently on each.
alter table public.ingredient_measurements enable row level security;

create policy ingredient_measurements_all
  on public.ingredient_measurements for all
  to authenticated
  using (household_id = public.current_household_id())
  with check (household_id = public.current_household_id());

-- No delete policy: rows are soft-deleted via is_deleted.
