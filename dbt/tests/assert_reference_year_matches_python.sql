-- Reference year, emissions and activity rebuilt in SQL must equal the Python columns.
select
    coalesce(python.site_id, dbt.site_id) as site_id,
    python.ref_emissions_t as python_t,
    dbt.ref_emissions_t as dbt_t
from {{ source('curated', 'sites') }} as python
full join {{ ref('dim_site') }} as dbt on python.site_id = dbt.site_id
where python.ref_year is distinct from dbt.ref_year
    or python.last_emission_year is distinct from dbt.last_emission_year
    or python.active is distinct from dbt.is_active
    or (python.ref_emissions_t is null) <> (dbt.ref_emissions_t is null)
    or abs(python.ref_emissions_t - dbt.ref_emissions_t) > 0.01
