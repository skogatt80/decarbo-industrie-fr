select site_year_id, emissions_t
from {{ ref('fct_site_emissions') }}
where emissions_t < 0
