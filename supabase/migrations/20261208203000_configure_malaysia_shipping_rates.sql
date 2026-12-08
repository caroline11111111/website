-- Establish provisional Malaysia domestic shipping rates.
-- Assumption: Penang is the dispatch origin, based on the existing Penang shipping setup.
-- Rates are provisional operational defaults and should be reconciled against the selected courier tariff before public launch.
-- Four inclusive/exclusive weight bands are used so every non-negative parcel weight matches exactly one active rate.

begin;

lock table public.shipping_zones in share row exclusive mode;
lock table public.shipping_rates in share row exclusive mode;

-- Retain previous configurations for audit/history, but replace the active MY rates consistently.
update public.shipping_rates r
set is_active = false,
    updated_at = now()
from public.shipping_zones z
where r.zone_id = z.id
  and z.country_code = 'MY'
  and z.is_active = true
  and r.is_active = true;

with zone_prices(zone_name, fee_0_1kg, fee_1_3kg, fee_3_5kg, fee_over_5kg) as (
  values
    ('Penang',             15.00::numeric, 20.00::numeric, 28.00::numeric, 40.00::numeric),
    ('Kedah',              18.00::numeric, 24.00::numeric, 33.00::numeric, 48.00::numeric),
    ('Perak',              18.00::numeric, 24.00::numeric, 33.00::numeric, 48.00::numeric),
    ('Perlis',             18.00::numeric, 24.00::numeric, 33.00::numeric, 48.00::numeric),
    ('Selangor',           20.00::numeric, 26.00::numeric, 36.00::numeric, 52.00::numeric),
    ('Kuala Lumpur',       20.00::numeric, 26.00::numeric, 36.00::numeric, 52.00::numeric),
    ('Putrajaya',          20.00::numeric, 26.00::numeric, 36.00::numeric, 52.00::numeric),
    ('Melaka',             22.00::numeric, 29.00::numeric, 40.00::numeric, 58.00::numeric),
    ('Negeri Sembilan',    22.00::numeric, 29.00::numeric, 40.00::numeric, 58.00::numeric),
    ('Pahang',             22.00::numeric, 29.00::numeric, 40.00::numeric, 58.00::numeric),
    ('Johor',              25.00::numeric, 33.00::numeric, 45.00::numeric, 65.00::numeric),
    ('Kelantan',           25.00::numeric, 33.00::numeric, 45.00::numeric, 65.00::numeric),
    ('Terengganu',         25.00::numeric, 33.00::numeric, 45.00::numeric, 65.00::numeric),
    ('Sabah',              35.00::numeric, 48.00::numeric, 68.00::numeric, 98.00::numeric),
    ('Sarawak',            35.00::numeric, 48.00::numeric, 68.00::numeric, 98.00::numeric),
    ('Labuan',             35.00::numeric, 48.00::numeric, 68.00::numeric, 98.00::numeric)
),
bands(min_weight_grams, max_weight_grams, fee_column) as (
  values
    (0, 1000, 'fee_0_1kg'),
    (1000, 3000, 'fee_1_3kg'),
    (3000, 5000, 'fee_3_5kg'),
    (5000, 2147483647, 'fee_over_5kg')
),
expanded as (
  select z.id as zone_id,
         b.min_weight_grams,
         b.max_weight_grams,
         case b.fee_column
           when 'fee_0_1kg' then p.fee_0_1kg
           when 'fee_1_3kg' then p.fee_1_3kg
           when 'fee_3_5kg' then p.fee_3_5kg
           else p.fee_over_5kg
         end as fee
  from public.shipping_zones z
  join zone_prices p on p.zone_name = z.zone_name
  cross join bands b
  where z.country_code = 'MY'
    and z.is_active = true
)
insert into public.shipping_rates (
  zone_id,
  min_weight_grams,
  max_weight_grams,
  base_fee_myr,
  additional_fee_myr,
  additional_unit_grams,
  is_active,
  calculation_type,
  flat_fee_myr,
  volume_fee_per_litre_myr,
  per_item_fee_myr
)
select
  zone_id,
  min_weight_grams,
  max_weight_grams,
  fee,
  0,
  0,
  true,
  'weight_based',
  0,
  0,
  0
from expanded;

-- Assert every active MY zone has four contiguous active weight bands and no gaps.
do $$
declare
  v_zone_count integer;
  v_bad_zone_count integer;
begin
  select count(*) into v_zone_count
  from public.shipping_zones
  where country_code = 'MY' and is_active = true;

  select count(*) into v_bad_zone_count
  from (
    select z.id
    from public.shipping_zones z
    left join public.shipping_rates r
      on r.zone_id = z.id and r.is_active = true
    where z.country_code = 'MY' and z.is_active = true
    group by z.id
    having count(r.id) <> 4
       or min(r.min_weight_grams) <> 0
       or max(r.max_weight_grams) <> 2147483647
       or bool_or(r.calculation_type <> 'weight_based')
  ) invalid_zones;

  if v_zone_count <> 16 or v_bad_zone_count <> 0 then
    raise exception 'Malaysia shipping setup validation failed: zones %, invalid zones %',
      v_zone_count, v_bad_zone_count;
  end if;
end;
$$;

commit;
