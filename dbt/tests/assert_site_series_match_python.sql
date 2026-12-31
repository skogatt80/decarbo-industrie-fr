-- The yearly series rebuilt in SQL must equal the `ges_<year>` columns written by Python.
with python_series as (
    unpivot {{ source('curated', 'base_sites') }}
    on columns('^ges_[0-9]{4}$')
    into name ges_column value emissions_t
),

expected as (
    select site_id, cast(right(ges_column, 4) as integer) as year, emissions_t
    from python_series
),

actual as (
    select emissions.site_id, emissions.year, emissions.emissions_t
    from {{ ref('fct_site_emissions') }} as emissions
    inner join {{ ref('dim_site') }} as sites on emissions.site_id = sites.site_id
    where sites.perimeter is not null and emissions.year >= 2008
)

select
    coalesce(expected.site_id, actual.site_id) as site_id,
    coalesce(expected.year, actual.year) as year,
    expected.emissions_t as python_t,
    actual.emissions_t as dbt_t
from expected
full join actual on expected.site_id = actual.site_id and expected.year = actual.year
where expected.site_id is null
    or actual.site_id is null
    or abs(expected.emissions_t - actual.emissions_t) > 0.01
