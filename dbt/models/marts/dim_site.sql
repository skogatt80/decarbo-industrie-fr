-- Reference year = latest EU ETS year (or latest year of any series without EU ETS data);
-- active = emitting that year. Same rule as `add_reference_emissions` in
-- ingest/build/perimeter.py.
with series as (
    select * from {{ ref('int_site_emissions_yearly') }}
),

reference as (
    select coalesce(max(year) filter (where emission_source = 'eu_ets'), max(year)) as ref_year
    from series
),

last_emission as (
    select site_id, max(year) as last_emission_year
    from series
    where emissions_t > 0
    group by site_id
)

select
    sites.*,
    reference.ref_year,
    at_reference.emissions_t as ref_emissions_t,
    last_emission.last_emission_year,
    coalesce(at_reference.emissions_t > 0, false) as is_active
from {{ ref('stg_sites') }} as sites
cross join reference
left join series as at_reference
    on sites.site_id = at_reference.site_id
    and reference.ref_year = at_reference.year
left join last_emission
    on sites.site_id = last_emission.site_id
