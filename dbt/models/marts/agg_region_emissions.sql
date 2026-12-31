-- Yearly emissions of the active sites of the perimeter, per region.
-- Same rule as `emission_series()` in decarbo/R/indicators.R: closed sites are left out of
-- every year, and missing years stay missing.
select
    concat_ws('|', coalesce(sites.region_code, 'inconnue'), emissions.year) as region_year_id,
    coalesce(sites.region_code, 'inconnue') as region_code,
    emissions.year,
    sum(emissions.emissions_t) as emissions_t,
    count(*) as n_reporting_sites
from {{ ref('fct_site_emissions') }} as emissions
inner join {{ ref('dim_site') }} as sites
    on emissions.site_id = sites.site_id
where sites.perimeter is not null and sites.is_active
group by all
having sum(emissions.emissions_t) > 0
