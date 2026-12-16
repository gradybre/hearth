-- Which record in an outside catalogue a food came from (packet §1).
--
-- A food saved from a USDA search keeps its macros and loses every trace of
-- where they came from: the match arrives keyed `usda:169248`, the save mints
-- a fresh UUID, and the FDC id is gone. That is fine until something needs to
-- ask USDA a second question — "what does a cup of this weigh?" — and finds
-- it has no way to name the food it is asking about. Matching by display name
-- is not an answer; two records can read the same and mean different foods.
--
-- A locator, in the same shape the measurement tables use: `fdc:169248`,
-- `off:<barcode>`. Nullable, because every food saved before today has no
-- answer and inventing one would be worse than the absence — those are the
-- foods the packet says may be relinked by hand against a verified reference.
--
-- Additive and nullable, so an older build that has never heard of the column
-- keeps writing rows without it and keeps reading rows that have it
-- (CLAUDE.md rule 9).
alter table public.foods
  add column if not exists external_ref text;

comment on column public.foods.external_ref is
  'Locator in the source catalogue — fdc:<id>, off:<barcode>. Null for a food '
  'entered by hand or saved before this column existed.';

-- Rule 8, the expensive half: a column the phone writes and `upsert_food` has
-- never heard of is a column every sync silently discards. Three features
-- were broken that way once, with every local check green. The functions are
-- replaced here in the same migration that adds the column.
--
-- All three of them, carried forward from
-- `20261210120000_preferred_serving_and_presence.sql`, which is the live
-- definition — not from `20260910090000_modifier_foods.sql`, which is where
-- the first version of this migration copied them from and which is three
-- migrations stale. That copy silently dropped the mass display mode, the
-- package-nutrition validation and the preferred serving; the
-- `package_nutrition.sql` guard caught it in CI with "upsert_food lost the
-- display mode: automatic".
--
-- `changed_foods` and `changed_foods_page` are here for a reason CI would not
-- have caught at all: they build the food payload the other phone reads. A
-- column that only `upsert_food` knows about travels up and never comes back
-- down, so the provenance would have been written by the phone that saved the
-- food and invisible on the other one for ever.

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
    id, household_id, name, brand, store_tag, barcode, external_ref,
    grams_per_millilitre,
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
    p_food ->> 'external_ref',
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
    external_ref         = excluded.external_ref,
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
    'external_ref', f.external_ref,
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
    'external_ref', f.external_ref,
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
