-- One series per site: verified EU ETS for ETS sites, declared IREP CO2 total otherwise.
-- Same rule as `site_series` in ingest/build/perimeter.py. The two sources overlap, so they
-- are never added together.
select
    emissions.site_id,
    emissions.year,
    emissions.emission_source,
    sum(emissions.emissions_t) as emissions_t
from {{ ref('stg_emissions') }} as emissions
inner join {{ ref('stg_sites') }} as sites
    on emissions.site_id = sites.site_id
    and emissions.emission_source = if(sites.is_ets, 'eu_ets', 'irep_co2_total')
where emissions.emission_status in ('verified', 'declared')
group by all
