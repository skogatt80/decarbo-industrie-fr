# Modèle de données (tables produites par `uv run decarbo all`)

Fichiers : `data/curated/<table>.parquet`, et les mêmes tables dans `data/warehouse.duckdb`.
Noms de tables et de colonnes en anglais (convention du code). Unités : tonnes de CO₂e (`_t`).

## Tables construites

### `sites` — une ligne par site industriel
Le périmètre réunit les installations fixes françaises de l'EU ETS (y compris celles qui ont fermé) et les
établissements IREP ayant déclaré au moins une fois un CO₂ total chiffré (≥ 10 kt/an).

| Colonne | Contenu |
|---|---|
| `site_id` | **Code AIOT** (10 chiffres) ; `eutl-<id>` pour une installation ETS sans permis numérique |
| `aiot`, `siret`, `siren`, `siret_source` | Identifiants. SIRET : parmi ceux de l'IREP (dernier millésime) et de Géorisques, le premier dont l'établissement est sur le site, sinon le premier invérifiable, sinon le déclaré (IREP d'abord) |
| `company` | Raison sociale (SIRENE) |
| `name`, `address`, `postal_code`, `insee_code`, `commune` | IREP > Géorisques > nom EU ETS |
| `department`, `region_code` | Codes COG (région 32 = Hauts-de-France) ; nuls pour les collectivités d'outre-mer (Saint-Martin, Saint-Pierre-et-Miquelon) et les sites non localisés |
| `lon`, `lat`, `coord_source` | WGS84 ; source par priorité : `irep` > `georisques` > `sirene` (SIRENE seulement si `siret_at_site` n'est pas faux) |
| `coord_gap_km` | Écart entre les positions IREP et Géorisques de l'usine (contrôle qualité ; > 5 km = coordonnée suspecte) |
| `siret_gap_km`, `siret_at_site` | Distance entre l'usine et l'établissement SIRENE du SIRET ; `siret_at_site` est faux quand cet établissement est dans une autre commune et à plus de 5 km (souvent le siège) |
| `is_ets`, `n_ets_installations` | Site couvert par l'EU ETS (une ou plusieurs installations) |
| `ets_name`, `ets_activity_code`, `ets_activity` | Installation ETS la plus émettrice du site |
| `ets_open`, `ets_closure_date`, `ets_last_verified_year` | Statut du compte ETS |
| `in_irep`, `irep_last_co2_year`, `eprtr_activity` | Présence dans l'IREP |
| `in_georisques`, `icpe_regime`, `ied`, `seveso_status`, `icpe_activity_status`, `inspection_service` | Attributs ICPE |
| `naf`, `naf25`, `employee_band`, `employee_band_year`, `admin_status` | SIRENE via recherche-entreprises (NAF rév. 2 sinon APE IREP ; tranche d'effectif INSEE ; A/F). Ils décrivent l'établissement du SIRET : à lire avec `siret_at_site` |
| `filiere`, `filiere_rule`, `filiere_conflict` | Filière (`referentiels/filiere_rules.csv`) : arbitrage manuel, sinon NACE du site si elle désigne une industrie, sinon activité EU ETS, sinon activité E-PRTR, sinon NACE, sinon « Autre ». `filiere_conflict` : NACE et activité ETS désignent des filières différentes |
| `inventory_sector` | Secteur de l'inventaire GES territorial (`Industrie hors Energie`, `Energie`, `Déchets`…) d'après la NACE |
| `carbon_leakage` | Classe NACE exposée aux fuites de carbone (Décision 2019/708) ; nul si seuls certains produits de la classe le sont, ou NACE inconnue |
| `is_industrial` | Filière nommée hors Énergie et Déchets, ou « Autre » avec une NACE du secteur industriel |
| `ges_source`, `ref_year`, `ref_emissions_t`, `last_emission_year`, `active` | Série retenue (`eu_ets` pour un site ETS, `irep_co2_total` sinon), année de référence (dernière année EU ETS), émissions cette année-là, dernière année émettrice ; `active` = émetteur l'année de référence |
| `perimeter`, `regional_rank`, `regional_top_n` | Périmètre (voir plus bas), rang régional parmi les sites industriels actifs, taille du TOP régional |

### Règles de périmètre (`perimeter`)
Univers : sites industriels ayant émis au cours des 5 dernières années (les sites fermés restent, avec
`active` = faux). Dans l'ordre :
1. `TOP 50 national` : sites des contrats de transition écologique (`referentiels/top50.csv`), quelle que
   soit leur activité ;
2. `TOP régional` : les N plus gros émetteurs actifs de la région (classement sur `ref_emissions_t`, TOP 50
   compris). Chaque région garde la même part de ses sites actifs que le TOP 40 des Hauts-de-France ;
3. `Industriel soumis à l'ETS` : les autres sites ETS ;
4. `Hors ETS` : les autres sites, connus par l'IREP seulement (CO₂ ≥ 10 kt/an une année au moins).

### `base_sites` — format de l'ancien `Base_sites`
Une ligne par site du périmètre : identité, localisation, périmètre, filière, fuites de carbone, NACE,
statut, puis une colonne `ges_<année>` par année depuis 2008 (série `ges_source`). Triée par périmètre puis
émissions de référence décroissantes. C'est la table que le calque privé pourra compléter.

Colonnes ajoutées en Phase 3 : `n_aids`, `aid_eur`, `aid_decarb_eur` (aides ADEME rattachées au site ; « décarb » =
familles décarbonation, chaleur fatale, biomasse, autres chaleurs renouvelables, CSR/biogaz, hydrogène),
`contract`, `objective_scope`, `base_year`, `target_2030_central_pct`, `target_2030_ambitious_pct`,
`target_2050_central_pct`, `target_2050_ambitious_pct` (contrat TOP 50, en % signé ; l'objectif vaut pour
`objective_scope`), `if_projects`, `if_grant_meur`, `if_expected_avoidance_t` (Innovation Fund, sur 10 ans).

### `site_aids` — aides ADEME rattachées aux sites
Une ligne par aide d'une entreprise qui possède un site industriel : `aid_id`, `siren`, `site_id` (nul si l'aide
reste au niveau de l'entreprise), `method` (`siren_commune`, `siret`, `siren_location`, `siren_single_site`,
`company`). Les règles sont décrites dans `docs/sources.md` (§ 5).

### `innovation_fund_projects`, `top50_objectives`
Copies typées des référentiels `innovation_fund_fr.csv` et `top50_objectives.csv`.

### `emissions` — format long
| Colonne | Contenu |
|---|---|
| `site_id`, `year`, `value_t` | |
| `source` | `eu_ets` (vérifié), `irep_co2_total`, `irep_co2_fossil`, `irep_co2_biomass` |
| `source_id` | Identifiant d'installation EU ETS, ou AIOT pour l'IREP |
| `status` | `verified`, `excluded` (exclu de l'ETS, valeur nulle), `declared`, `below_threshold` (valeur nulle) |

Un site ETS a souvent **deux** séries : `eu_ets` et `irep_co2_total`. C'est le recoupement. Pour un total
par site, on additionne les `source_id` d'**une seule** source.

### `allocations` — quotas gratuits EU ETS
`site_id`, `installation_id`, `year`, `allocation_t`, `allocation_reserve_t`, `allocation_transitional_t`,
`free_allocation_t` (la somme des trois).

### `site_identifiers` — table de passage
`site_id`, `scheme` (`aiot`, `siret`, `eu_ets_installation`, `eu_ets_permit`), `value`, `source`, `method`.
Une installation ETS sans permis exploitable rattachée à la main (`referentiels/aiot_overrides.csv`) porte
`source` = `aiot_overrides`, `method` = `manual_override`.
Un même AIOT confirmé par plusieurs sources (`eu_registry`, `irep`, `georisques`) donne autant de lignes.
Tous les SIRET connus d'un site, historiques compris, y figurent : c'est utile pour rattacher les aides.

## Tables sources (normalisées, sans agrégation)
`ets_installations`, `irep_establishments` (tous millésimes), `georisques_icpe`, `sirene_establishments`,
`ademe_aids` (enrichie de `aid_id`, `aid_family`, `lever`, `levers`, `is_study`). Le `journal` donne le statut de chaque source lors du dernier run
(`ok`, `partial`, `unavailable`, `skipped`).
