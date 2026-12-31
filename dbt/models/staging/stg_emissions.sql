select
    concat_ws('|', site_id, source, source_id, year) as emission_id,
    site_id,
    source as emission_source,
    source_id,
    year,
    value_t as emissions_t,
    status as emission_status
from {{ source('curated', 'emissions') }}
