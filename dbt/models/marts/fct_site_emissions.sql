select
    concat_ws('|', site_id, year) as site_year_id,
    site_id,
    year,
    emission_source,
    emissions_t
from {{ ref('int_site_emissions_yearly') }}
