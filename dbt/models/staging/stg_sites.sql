select
    site_id,
    name as site_name,
    commune,
    department,
    region_code,
    filiere,
    perimeter,
    is_ets,
    lon,
    lat
from {{ source('curated', 'sites') }}
