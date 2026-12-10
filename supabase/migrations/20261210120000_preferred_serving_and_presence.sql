-- Phase 2a's three data contracts (docs/reviews/2026-12-10-food-creation/
-- PHASE2A_COMPATIBILITY_DESIGN.md, spec §4).
--
-- Two new columns and a wider package payload. Everything here is additive
-- and every absence reads as today's behaviour, because two phones update at
-- different moments (CLAUDE.md rule 9) and a column that reinterprets data
-- already on one of them is how a release breaks a kitchen.
--
-- ── Contract 1: which serving to lead with ─────────────────────────────────
--
-- Deliberately not the food's first serving, which is the denominator the
-- plan and repeat maths divide by. Those were two jobs one field was doing
-- badly: the only way to change what a food offered first was to reorder its
-- servings, which moves the denominator with it.
--
-- Nullable, no default, no backfill. Every row in this database means "no
-- preference expressed", which is read as the first serving — exactly what
-- happens today.
--
-- No foreign key to food_serving_options, and that is considered. `upsert_food`
-- deletes and reinserts every serving row on each write, so a key would have
-- to be satisfied mid-transaction against rows that momentarily do not exist.
-- And no validation that the named serving exists: the client falls back to
-- the first serving when it does not, so refusing the write would strand a
-- food that cannot be saved over a preference nobody was shown -- the same
-- reasoning the version-1 package_nutrition migration recorded for its own
-- serving reference.

alter table public.foods
  add column if not exists preferred_serving_id uuid;

comment on column public.foods.preferred_serving_id is
  'Which serving to lead with on screen. Not the nutrition denominator -- '
  'that is the first serving by sort_order, and this deliberately does not '
  'move it. Null means no preference, read as the first serving. Not '
  'validated against food_serving_options: the client falls back when it '
  'names a row that is gone, and refusing the write would strand the food.';

-- ── Contract 3: which majors were actually stated ──────────────────────────
--
-- kcal, protein_g, carb_g and fat_g all carry `default 0`, so "I did not
-- enter this" and "this food has none of it" are the same stored value for
-- the four nutrients that matter most. The minor three got this right by
-- being nullable with no default.
--
-- Recorded beside the values rather than by making them nullable. Making them
-- nullable is the honest shape and is also a table rebuild on the client,
-- where a rebuild applies new constraints to every row it copies and can
-- leave a device unable to open its own database -- the note on
-- food_serving_options.is_modifier records that. Presence alongside cannot.
--
-- Null means **no record was kept**, which is read as all four stated. The
-- empty string is a different answer: a row stating none of them. Nothing
-- historical is reinterpreted, and no frozen macro_snapshot is touched.
--
-- No check constraint, and that is deliberate too. The client's decoder skips
-- a nutrient name it does not recognise rather than failing the row, so that
-- a build meeting data from a newer one loses one claim instead of a food. A
-- strict vocabulary check here would undo exactly that tolerance: the day a
-- later release adds a fifth name, every food carrying it would fail its
-- whole upsert and stop syncing -- with the name, macro and serving edits
-- made alongside it.

alter table public.food_serving_options
  add column if not exists stated_nutrients text;

comment on column public.food_serving_options.stated_nutrients is
  'Comma-separated subset of kcal, protein, carb, fat: which of the four '
  'majors somebody actually entered. NULL means no record was kept, read as '
  'all four stated -- it is not the empty string, which states none of them. '
  'Deliberately unconstrained so an unrecognised future name costs one claim '
  'rather than the whole food''s sync.';

-- ── Contract 2: broader reviewed portion equivalences ──────────────────────
--
-- No column. The record is already version-stamped jsonb and an unrecognised
-- version is already refused, which is the machinery this needs.
--
-- Version 1 could state exactly one relation -- a mass package against a
-- volume serving -- and refused the rest on purpose. Version 2 says which of
-- five relations it means, says whether a human has confirmed it, and may
-- name the state it was measured in.
--
-- Version 1 records are untouched: same keys, same rules, same bytes. A
-- version-1 record is still what the client writes for a plain
-- mass-package/volume-serving link, so an ordinary package link made on the
-- new build still applies on a phone that has not updated. Only the four new
-- shapes are written as version 2, and an older build holds those inert --
-- the right failure direction, and the link is waiting rather than lost.

-- One amount snapshot. Unchanged for mass and volume; gains the count units,
-- which version 2 needs on one side of a named count or a multipack and which
-- version 1 will still never ask for.
create or replace function public.package_nutrition_amount_is_valid(
  p_amount jsonb,
  p_kind text
)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case
    when jsonb_typeof(p_amount) is distinct from 'object' then false
    when jsonb_typeof(p_amount -> 'canonical_amount') is distinct from 'number'
      then false
    when (p_amount ->> 'canonical_amount')::numeric <= 0 then false
    when (p_amount ->> 'canonical_amount')::numeric
         > 1.7976931348623157e308::numeric then false
    when (p_amount ->> 'kind') is distinct from p_kind then false
    when p_kind = 'mass'
      and (p_amount ->> 'unit') in ('g', 'kg', 'oz', 'lb') then true
    when p_kind = 'volume'
      and (p_amount ->> 'unit') in (
        'tsp', 'tbsp', 'cup', 'fl_oz', 'ml', 'l',
        'pt', 'pint', 'qt', 'quart', 'gal', 'gallon'
      ) then true
    -- Every count unit the client can author. A copy of a list kept in Dart,
    -- for the same reason the volume list is: admitting a spelling the client
    -- never writes costs nothing, because the kind must still agree.
    when p_kind = 'count'
      and (p_amount ->> 'unit') in (
        'item', 'clove', 'slice', 'pinch', 'scoop', 'bar', 'package',
        'packet', 'container', 'bottle', 'can', 'piece', 'patty', 'stick',
        'square', 'tortilla'
      ) then true
    else false
  end
$$;

comment on function public.package_nutrition_amount_is_valid(jsonb, text) is
  'One amount snapshot inside a package_nutrition record: an object with a '
  'positive canonical_amount, the kind asked for, and a recognised unit of '
  'that dimension. Mass, volume and count.';

-- Which pair of dimensions each relation joins. Separate so the validator
-- below reads as the rule rather than as a nest of branches, and so the
-- client's `_kindsAgreeWithRelation` has one thing to be compared against.
create or replace function public.package_equivalence_kinds(
  p_relation text,
  p_package_kind text,
  p_serving_kind text
)
returns boolean
language sql
immutable
parallel safe
set search_path = ''
as $$
  select case p_relation
    -- Version 1's only shape, and the only one that implies a density.
    when 'packageToServing' then
      p_package_kind = 'mass' and p_serving_kind = 'volume'
    when 'packageToMass' then
      p_package_kind = 'mass' and p_serving_kind = 'mass'
    when 'volumeToVolume' then
      p_package_kind = 'volume' and p_serving_kind = 'volume'
    -- "About 12 cloves in this bulb". The count is on the serving side: a
    -- counted package against a counted serving says nothing at all.
    when 'namedCount' then
      p_package_kind in ('mass', 'volume') and p_serving_kind = 'count'
    -- A box of six bars: counted package, measured or counted serving.
    when 'multipack' then
      p_package_kind = 'count'
    else false
  end
$$;

comment on function public.package_equivalence_kinds(text, text, text) is
  'Whether a version-2 package_nutrition relation joins the two dimensions '
  'it claims to. Mirrors PackageNutrition._kindsAgreeWithRelation in Dart.';

-- The whole record, now for version 1 or version 2.
create or replace function public.package_nutrition_is_valid(p_record jsonb)
returns boolean
language plpgsql
immutable
parallel safe
set search_path = ''
as $$
declare
  v_version numeric;
  v_relation text;
begin
  -- No relation at all is the ordinary state, not a failure.
  if p_record is null then
    return true;
  end if;

  if jsonb_typeof(p_record) is distinct from 'object' then
    return false;
  end if;

  if octet_length(p_record::text) > 4096 then
    return false;
  end if;

  -- Two statements rather than one `or`: Postgres does not promise to
  -- evaluate the operands of `or` left to right, so a cast behind a type test
  -- can still run against 'one' and raise 22P02 -- and a raise inside a check
  -- constraint is a 500 where a refusal was meant.
  if jsonb_typeof(p_record -> 'version') is distinct from 'number' then
    return false;
  end if;
  v_version := (p_record ->> 'version')::numeric;
  -- A version this schema does not understand is still not stored. The set
  -- grew; the rule did not.
  if v_version not in (1, 2) then
    return false;
  end if;

  if jsonb_typeof(p_record -> 'servings_per_package') is distinct from 'number'
  then
    return false;
  end if;
  if (p_record ->> 'servings_per_package')::numeric <= 0 then
    return false;
  end if;
  if (p_record ->> 'servings_per_package')::numeric
     > 1.7976931348623157e308::numeric then
    return false;
  end if;

  if jsonb_typeof(p_record -> 'serving_option_id') is distinct from 'string'
     or length(trim(p_record ->> 'serving_option_id')) = 0 then
    return false;
  end if;

  if jsonb_typeof(p_record -> 'is_approximate') is distinct from 'boolean' then
    return false;
  end if;

  if jsonb_typeof(p_record -> 'source') is distinct from 'string'
     or (p_record ->> 'source') not in ('manual', 'photos', 'mixed') then
    return false;
  end if;

  if v_version = 1 then
    -- Unchanged, line for line. A version-1 record that validated before
    -- this migration validates after it.
    if not public.package_nutrition_amount_is_valid(
         p_record -> 'serving_amount', 'volume') then
      return false;
    end if;
    if not public.package_nutrition_amount_is_valid(
         p_record -> 'package_amount', 'mass') then
      return false;
    end if;
    if jsonb_typeof(p_record -> 'basis') is distinct from 'string'
       or (p_record ->> 'basis') <> 'as_packaged' then
      return false;
    end if;
    -- And it must not carry version 2's keys. A record claiming version 1
    -- with a relation on it is a newer build's payload with the wrong number
    -- on it, which is the one shape that would be read under the wrong rules.
    if p_record ? 'relation' or p_record ? 'status' then
      return false;
    end if;
    return true;
  end if;

  -- Version 2 from here.

  -- Both required, with no default. A record silent about its relation is one
  -- whose rules cannot be chosen, and "did a human look at this" is not a
  -- question with a safe default (non-negotiable 4).
  if jsonb_typeof(p_record -> 'relation') is distinct from 'string' then
    return false;
  end if;
  v_relation := p_record ->> 'relation';
  if v_relation not in (
       'packageToServing', 'packageToMass', 'volumeToVolume',
       'namedCount', 'multipack'
     ) then
    return false;
  end if;

  if jsonb_typeof(p_record -> 'status') is distinct from 'string'
     or (p_record ->> 'status') not in ('confirmed', 'needs_review') then
    return false;
  end if;

  -- A state somebody says they measured in. Wider than version 1's single
  -- value because it is now recorded rather than inferred -- and the client
  -- still refuses to convert from anything but as-packaged, so R9's rule
  -- about packing liquid is not weakened by storing the fact.
  if jsonb_typeof(p_record -> 'basis') is distinct from 'string'
     or (p_record ->> 'basis') not in
        ('as_packaged', 'drained', 'cooked', 'dry') then
    return false;
  end if;

  -- The two snapshots must be the dimensions the relation claims. Shape
  -- first, so the kind comparison below is reading a value that exists.
  if jsonb_typeof(p_record -> 'serving_amount') is distinct from 'object'
     or jsonb_typeof(p_record -> 'package_amount') is distinct from 'object'
  then
    return false;
  end if;
  if not public.package_equivalence_kinds(
       v_relation,
       p_record -> 'package_amount' ->> 'kind',
       p_record -> 'serving_amount' ->> 'kind'
     ) then
    return false;
  end if;
  if not public.package_nutrition_amount_is_valid(
       p_record -> 'serving_amount',
       p_record -> 'serving_amount' ->> 'kind') then
    return false;
  end if;
  if not public.package_nutrition_amount_is_valid(
       p_record -> 'package_amount',
       p_record -> 'package_amount' ->> 'kind') then
    return false;
  end if;

  return true;
end;
$$;

comment on function public.package_nutrition_is_valid(jsonb) is
  'True for SQL NULL, or for a complete version-1 or version-2 '
  'package_nutrition record within 4 KiB. Version 1''s rules are unchanged. '
  'Never raises and never returns null, so the check constraint it backs '
  'denies rather than erroring.';

-- Restated so the new validator is the one the constraint uses. `add
-- constraint` by name, after a `drop ... if exists`, because `add column if
-- not exists ... check (...)` skips the check silently when the column is
-- already there.
alter table public.foods
  drop constraint if exists foods_package_nutrition_valid,
  add constraint foods_package_nutrition_valid
    check (public.package_nutrition_is_valid(package_nutrition));

-- ── All three sync functions restated in full ──────────────────────────────
--
-- `create or replace` replaces the whole body, so anything not repeated here
-- is deleted. Last defined entire in 20260919110000_package_nutrition.sql,
-- and everything they did is carried forward unchanged: the presence rule on
-- mass_display_mode and package_nutrition, the deliberate absence of
-- `coalesce` on the minor nutrients, the newly-submitted-relation checks, and
-- the delete of the old serving rows *before* the food is upserted, which is
-- what lets a modifier be turned back into an ordinary food.
--
-- What is new: preferred_serving_id follows the same key-presence rule, and
-- stated_nutrients rides on each serving row with no coalesce, for the same
-- reason fibre has none.

create or replace function public.upsert_food(p_food jsonb)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_food_id uuid := (p_food ->> 'id')::uuid;
  v_is_modifier boolean :=
    coalesce((p_food ->> 'is_modifier')::boolean, false);
  -- Silence and an explicit null are different answers, and only `?` can
  -- tell them apart.
  v_has_mass_display boolean := p_food ? 'mass_display_mode';
  v_mass_display text :=
    coalesce(p_food ->> 'mass_display_mode', 'automatic');
  v_has_package_nutrition boolean := p_food ? 'package_nutrition';
  -- Contract 1, and the same presence rule as the two above it: an omitted
  -- key is an older client with nothing to say, an explicit null is somebody
  -- clearing the preference.
  v_has_preferred_serving boolean := p_food ? 'preferred_serving_id';
  v_preferred_serving uuid :=
    nullif(p_food ->> 'preferred_serving_id', '')::uuid;
  -- `->` gives back the jsonb null for an explicit null, which is not the
  -- SQL null the column wants.
  v_package_nutrition jsonb :=
    nullif(p_food -> 'package_nutrition', 'null'::jsonb);
  v_option jsonb;
  v_snapshot jsonb;
  v_existing_found boolean;
  v_existing_package_nutrition jsonb;
begin
  -- What this row already says, read under the caller's own policies -- a
  -- food in another household simply is not found, and the insert below
  -- would refuse it anyway.
  --
  -- Deliberately not `for update`: locking a row demands the UPDATE policy
  -- for something the caller may only be entitled to read, and the
  -- `on conflict do update` below takes its own lock in any case. This read
  -- only decides whether the incoming record needs checking, so the worst a
  -- concurrent write can do is leave stale evidence that some transaction
  -- had already validated -- never store a relation nothing checked.
  select true, f.package_nutrition
    into v_existing_found, v_existing_package_nutrition
  from public.foods f
  where f.id = v_food_id;
  -- ── A newly submitted relation must describe this food ───────────────────
  --
  -- Only when the payload actually carries one. A write that says nothing
  -- about the relation is not a claim about it, and must not be able to fail
  -- on account of one -- otherwise an old client that deletes the named
  -- serving could never save this food again.
  if v_has_package_nutrition and v_package_nutrition is not null then
    if not public.package_nutrition_is_valid(v_package_nutrition) then
      raise exception
        'package_nutrition is not a complete version 1 record'
        using errcode = 'check_violation';
    end if;

    -- Only when the relation is actually changing, or the food is new.
    -- Sending back exactly what is already stored is not a claim about
    -- anything: it is what every ordinary edit does. An old client may have
    -- moved or removed the serving the stored record names, and refusing
    -- that resend would leave the food uneditable for ever, over a relation
    -- the user was never shown. The record stays as stale evidence and the
    -- client decides, which is the whole of the plan's staleness rule.
    if coalesce(v_existing_found, false)
       and v_existing_package_nutrition is not distinct from v_package_nutrition
    then
      null;
    else

    select o into v_option
    from jsonb_array_elements(
      coalesce(p_food -> 'serving_options', '[]'::jsonb)
    ) as o
    where o ->> 'id' = v_package_nutrition ->> 'serving_option_id'
    limit 1;

    if v_option is null then
      raise exception
        'package_nutrition names serving % , which this food does not have',
        v_package_nutrition ->> 'serving_option_id'
        using errcode = 'check_violation';
    end if;

    -- The snapshot is what the user reviewed. If it disagrees with the
    -- serving being saved alongside it, the two arrived out of step and the
    -- relation is about a serving that no longer exists in that form.
    v_snapshot := v_package_nutrition -> 'serving_amount';

    if (v_option ->> 'amount_kind') is distinct from (v_snapshot ->> 'kind')
       or (v_option ->> 'amount_unit') is distinct from (v_snapshot ->> 'unit')
    then
      raise exception
        'package_nutrition was reviewed against a different serving measure'
        using errcode = 'check_violation';
    end if;

    -- Relative, with an absolute floor, so the same number written by two
    -- clients at different precisions still agrees.
    if abs(
         (v_option ->> 'amount_canonical')::numeric
         - (v_snapshot ->> 'canonical_amount')::numeric
       ) > 1e-9 * greatest(
            1.0,
            abs((v_option ->> 'amount_canonical')::numeric),
            abs((v_snapshot ->> 'canonical_amount')::numeric)
          )
    then
      raise exception
        'package_nutrition was reviewed against a different serving amount'
        using errcode = 'check_violation';
    end if;

    end if;
  end if;

  -- Before the upsert, deliberately: with the composite modifier foreign key
  -- in place, upserting first would cascade a cleared flag into serving rows
  -- that still hold negatives.
  delete from public.food_serving_options where food_id = v_food_id;

  insert into public.foods (
    id, household_id, name, brand, store_tag, barcode, grams_per_millilitre,
    source, macros_overridden, is_default, is_zero_calorie, is_modifier,
    is_deleted,
    walmart_item_id, pack_canonical, pack_kind, pack_unit,
    menu_group, menu_order,
    mass_display_mode, package_nutrition, preferred_serving_id,
    updated_at
  )
  values (
    v_food_id,
    (p_food ->> 'household_id')::uuid,
    p_food ->> 'name',
    p_food ->> 'brand',
    p_food ->> 'store_tag',
    p_food ->> 'barcode',
    (p_food ->> 'grams_per_millilitre')::numeric,
    coalesce(p_food ->> 'source', 'manual'),
    coalesce((p_food ->> 'macros_overridden')::boolean, false),
    coalesce((p_food ->> 'is_default')::boolean, false),
    coalesce((p_food ->> 'is_zero_calorie')::boolean, false),
    v_is_modifier,
    coalesce((p_food ->> 'is_deleted')::boolean, false),
    p_food ->> 'walmart_item_id',
    (p_food ->> 'pack_canonical')::numeric,
    p_food ->> 'pack_kind',
    p_food ->> 'pack_unit',
    p_food ->> 'menu_group',
    (p_food ->> 'menu_order')::integer,
    -- Defaults apply on insert only. A food this server has never seen has
    -- no preference to preserve.
    case when v_has_mass_display then v_mass_display else 'automatic' end,
    case when v_has_package_nutrition then v_package_nutrition else null end,
    -- Defaults apply on insert only: a food this server has never seen has no
    -- preference to preserve.
    case when v_has_preferred_serving then v_preferred_serving else null end,
    coalesce((p_food ->> 'updated_at')::timestamptz, now())
  )
  on conflict (id) do update set
    household_id         = excluded.household_id,
    name                 = excluded.name,
    brand                = excluded.brand,
    store_tag            = excluded.store_tag,
    barcode              = excluded.barcode,
    grams_per_millilitre = excluded.grams_per_millilitre,
    source               = excluded.source,
    macros_overridden    = excluded.macros_overridden,
    is_default           = excluded.is_default,
    is_zero_calorie      = excluded.is_zero_calorie,
    is_modifier          = excluded.is_modifier,
    is_deleted           = excluded.is_deleted,
    walmart_item_id      = excluded.walmart_item_id,
    pack_canonical       = excluded.pack_canonical,
    pack_kind            = excluded.pack_kind,
    pack_unit            = excluded.pack_unit,
    menu_group           = excluded.menu_group,
    menu_order           = excluded.menu_order,
    -- Omitted means "I have nothing to say about this", which an older build
    -- says about both of these on every write it makes.
    mass_display_mode    = case
                             when v_has_mass_display then v_mass_display
                             else foods.mass_display_mode
                           end,
    package_nutrition    = case
                             when v_has_package_nutrition
                               then v_package_nutrition
                             else foods.package_nutrition
                           end,
    preferred_serving_id = case
                             when v_has_preferred_serving
                               then v_preferred_serving
                             else foods.preferred_serving_id
                           end,
    updated_at           = excluded.updated_at;

  insert into public.food_serving_options (
    id, food_id, label, amount_canonical, amount_kind, amount_unit,
    kcal, protein_g, carb_g, fat_g,
    fiber_g, sodium_mg, cholesterol_mg,
    is_modifier, sort_order, stated_nutrients
  )
  select
    (o ->> 'id')::uuid, v_food_id, o ->> 'label',
    (o ->> 'amount_canonical')::numeric, o ->> 'amount_kind',
    o ->> 'amount_unit',
    coalesce((o ->> 'kcal')::numeric, 0),
    coalesce((o ->> 'protein_g')::numeric, 0),
    coalesce((o ->> 'carb_g')::numeric, 0),
    coalesce((o ->> 'fat_g')::numeric, 0),
    -- Deliberately no `coalesce`. A serving whose payload is silent about
    -- fibre is silent, not zero, and this is the line where that would be
    -- lost for good.
    (o ->> 'fiber_g')::numeric,
    (o ->> 'sodium_mg')::numeric,
    (o ->> 'cholesterol_mg')::numeric,
    -- From the food, never from the serving.
    v_is_modifier,
    coalesce((o ->> 'sort_order')::integer, 0),
    -- Deliberately no `coalesce`, like the three above. A payload silent
    -- about which majors were stated kept no record, which every build reads
    -- as all four -- and the empty string is the different answer, a serving
    -- stating none of them. A `coalesce(..., '')` here would turn the first
    -- into the second for every older client's write.
    o ->> 'stated_nutrients'
  from jsonb_array_elements(
    coalesce(p_food -> 'serving_options', '[]'::jsonb)
  ) as o;
end;
$$;

create or replace function public.changed_foods(p_since timestamptz default null)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', f.id,
    'household_id', f.household_id,
    'name', f.name,
    'brand', f.brand,
    'store_tag', f.store_tag,
    'barcode', f.barcode,
    'grams_per_millilitre', f.grams_per_millilitre,
    'source', f.source,
    'macros_overridden', f.macros_overridden,
    'is_default', f.is_default,
    'is_zero_calorie', f.is_zero_calorie,
    'is_modifier', f.is_modifier,
    'is_deleted', f.is_deleted,
    'walmart_item_id', f.walmart_item_id,
    'pack_canonical', f.pack_canonical,
    'pack_kind', f.pack_kind,
    'pack_unit', f.pack_unit,
    'menu_group', f.menu_group,
    'menu_order', f.menu_order,
    'mass_display_mode', f.mass_display_mode,
    'package_nutrition', f.package_nutrition,
    'preferred_serving_id', f.preferred_serving_id,
    'updated_at', f.updated_at,
    'serving_options', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id, 'food_id', o.food_id, 'label', o.label,
        'amount_canonical', o.amount_canonical, 'amount_kind', o.amount_kind,
        'amount_unit', o.amount_unit, 'kcal', o.kcal,
        'protein_g', o.protein_g, 'carb_g', o.carb_g, 'fat_g', o.fat_g,
        'fiber_g', o.fiber_g, 'sodium_mg', o.sodium_mg,
        'cholesterol_mg', o.cholesterol_mg,
        'sort_order', o.sort_order,
        'stated_nutrients', o.stated_nutrients
      ) order by o.sort_order)
      from public.food_serving_options o where o.food_id = f.id
    ), '[]'::jsonb)
  )
  from public.foods f
  where p_since is null or f.updated_at >= p_since
  order by f.updated_at;
$$;

-- Paged pulls carry the same food payload as legacy pulls.
create or replace function public.changed_foods_page(
  p_since timestamptz default null,
  p_after_updated_at timestamptz default null,
  p_after_id uuid default null,
  p_limit integer default 500
)
returns setof jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', f.id,
    'household_id', f.household_id,
    'name', f.name,
    'brand', f.brand,
    'store_tag', f.store_tag,
    'barcode', f.barcode,
    'grams_per_millilitre', f.grams_per_millilitre,
    'source', f.source,
    'macros_overridden', f.macros_overridden,
    'is_default', f.is_default,
    'is_zero_calorie', f.is_zero_calorie,
    'is_modifier', f.is_modifier,
    'is_deleted', f.is_deleted,
    'walmart_item_id', f.walmart_item_id,
    'pack_canonical', f.pack_canonical,
    'pack_kind', f.pack_kind,
    'pack_unit', f.pack_unit,
    'menu_group', f.menu_group,
    'menu_order', f.menu_order,
    'mass_display_mode', f.mass_display_mode,
    'package_nutrition', f.package_nutrition,
    'preferred_serving_id', f.preferred_serving_id,
    'updated_at', f.updated_at,
    'serving_options', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', o.id, 'food_id', o.food_id, 'label', o.label,
        'amount_canonical', o.amount_canonical, 'amount_kind', o.amount_kind,
        'amount_unit', o.amount_unit, 'kcal', o.kcal,
        'protein_g', o.protein_g, 'carb_g', o.carb_g, 'fat_g', o.fat_g,
        'fiber_g', o.fiber_g, 'sodium_mg', o.sodium_mg,
        'cholesterol_mg', o.cholesterol_mg,
        'sort_order', o.sort_order,
        'stated_nutrients', o.stated_nutrients
      ) order by o.sort_order)
      from public.food_serving_options o where o.food_id = f.id
    ), '[]'::jsonb)
  )
  from public.foods f
  where (p_since is null or f.updated_at >= p_since)
    -- Keyset: everything sorted after the last row the caller saw.
    -- `(updated_at, id)` because `updated_at` alone is not unique, and a
    -- cursor that cannot move is a page that repeats for ever.
    and (
      p_after_updated_at is null
      or f.updated_at > p_after_updated_at
      or (f.updated_at = p_after_updated_at and f.id > p_after_id)
    )
  order by f.updated_at, f.id
  limit greatest(1, least(p_limit, 1000));
$$;
