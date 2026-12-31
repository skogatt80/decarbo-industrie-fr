select
    concat_ws('|', installation_id, year) as allocation_id,
    site_id,
    installation_id,
    year,
    free_allocation_t
from {{ source('curated', 'allocations') }}
