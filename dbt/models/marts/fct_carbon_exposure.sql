-- Verified emissions minus free allocation, per EU ETS site and year.
-- Same rule as `carbon_exposure()` in decarbo/R/indicators.R, for every year.
with free_allocation as (
    select site_id, year, sum(free_allocation_t) as free_t
    from {{ ref('stg_allocations') }}
    group by site_id, year
)

select
    emissions.site_year_id,
    emissions.site_id,
    emissions.year,
    emissions.emissions_t as verified_t,
    coalesce(free_allocation.free_t, 0) as free_t,
    emissions.emissions_t - coalesce(free_allocation.free_t, 0) as shortfall_t
from {{ ref('fct_site_emissions') }} as emissions
left join free_allocation
    on emissions.site_id = free_allocation.site_id
    and emissions.year = free_allocation.year
where emissions.emission_source = 'eu_ets'
