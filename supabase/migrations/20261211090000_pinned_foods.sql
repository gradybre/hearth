-- Personal pinned foods (docs/reviews/2026-12-10-nutrition, N13; spec §4).
--
-- A food somebody reaches for daily stays to hand after it drops out of
-- recents, with the portion they always log it as.
--
-- ── Why this is not a household ingredient default ─────────────────────────
--
-- The two look alike and do opposite things. `foods.is_default` and the
-- remembered ingredient matches change what every recipe in the house
-- resolves a wording to, for both people. This changes what *you* are offered
-- when you log. N13 says to keep them apart, and the key is why: pinning a
-- protein shake must not quietly decide what "protein powder" means in your
-- partner's recipe. So (user_id, food_id), like recipe_favorites, and the
-- policy below is the same user-scoped one.
--
-- ── Why there is no is_deleted column ──────────────────────────────────────
--
-- Non-negotiable 3 names five tables a user can delete from and requires a
-- soft delete on each, because an absence cannot travel to the other phone.
-- This table satisfies that requirement by a different mechanism, the one
-- recipe_favorites and recipe_collections already use: the client fetches it
-- whole on every pass and reconciles by replacement, so absence *is* the
-- signal and it does travel. `supabase_remote_gateway.softDeleteTables`
-- records why those two are deliberately absent from that set — a flag as
-- well would be a second mechanism for the same fact, and the two would
-- eventually disagree about which pin is gone.
--
-- Flagged rather than assumed: this is a reading of a non-negotiable, not an
-- exception to it, and `pinned_food_store_test` proves an unpin reaches a
-- second device.
--
-- ── Why serving_option_id has no foreign key ───────────────────────────────
--
-- The same reason foods.preferred_serving_id has none, recorded in
-- 20261210120000: `upsert_food` deletes and reinserts every serving row on
-- each write, so a key would have to be satisfied mid-transaction against
-- rows that momentarily do not exist. A pin naming a serving that has since
-- gone falls back to the food's own preference on the client, which is a
-- better failure than a pin that cannot be saved.

create table if not exists public.pinned_foods (
  user_id uuid not null references auth.users (id) on delete cascade,
  food_id uuid not null references public.foods (id) on delete cascade,
  serving_option_id uuid,
  -- Null means one. A stored zero would be a pin for eating none of it.
  amount numeric check (amount is null or amount > 0),
  sort_order integer not null default 0,
  updated_at timestamptz not null default now(),
  primary key (user_id, food_id)
);

comment on table public.pinned_foods is
  'Foods one person keeps to hand, with the portion they log them as '
  '(review N13). User-scoped, like recipe_favorites: deliberately NOT a '
  'household ingredient default, which would change what other people''s '
  'recipes match. Reconciled by whole-table replacement, so no is_deleted '
  'column -- see the migration header.';

comment on column public.pinned_foods.serving_option_id is
  'Which serving to log this as. Null means the food''s own preference. Not '
  'validated and no foreign key: upsert_food reinserts every serving row per '
  'write, and the client falls back when the named row is gone.';

comment on column public.pinned_foods.amount is
  'How many of that serving. Null means one.';

-- Read down a user's own list, which is the only way it is ever read.
create index if not exists pinned_foods_user_idx
  on public.pinned_foods (user_id, sort_order);

alter table public.pinned_foods enable row level security;

-- Default-deny with one explicit policy (non-negotiable 2), enabled in the
-- same change that creates the table.
--
-- Your partner does not see what you pinned, and `food_is_mine` keeps a pin
-- from naming a food outside the household — the same pair of conditions
-- recipe_favorites uses, for the same two reasons.
create policy pinned_foods_all
  on public.pinned_foods for all
  to authenticated
  using (user_id = (select auth.uid()))
  with check (
    user_id = (select auth.uid())
    and public.food_is_mine(food_id)
  );
