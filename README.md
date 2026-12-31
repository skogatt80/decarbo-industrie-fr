# decarbo-industrie-fr

[![ci](https://github.com/skogatt80/decarbo-industrie-fr/actions/workflows/ci.yml/badge.svg)](https://github.com/skogatt80/decarbo-industrie-fr/actions/workflows/ci.yml)
[![licence: MIT](https://img.shields.io/badge/licence-MIT-blue)](LICENSE)

**EN.** Mapping and tracking the decarbonisation of French industrial sites, rebuilt **from public
data only** (EU ETS, IREP, Géorisques, SIRENE, ADEME). A Python pipeline (uv, httpx, Polars,
DuckDB) downloads the sources and links them into Parquet tables keyed on the AIOT site code; an R
package computes indicators, emission trajectories against national targets (SNBC, Fit for 55,
TOP 50 contracts) and maps; a Shiny app explores any territory (France, region, département,
industrial zone).

Cartographie et suivi de la décarbonation des sites industriels français, construits
**uniquement à partir de données publiques** (EU ETS, IREP, Géorisques, SIRENE, ADEME).

![Synthèse Hauts-de-France : émissions des sites actifs, écart à la trajectoire SNBC 2, carte des sites](docs/img/synthese-hdf.png)

![Trajectoires France : écarts aux cibles par périmètre (TOP 50, ETS, tous sites)](docs/img/trajectoires-france.png)

> Projet en construction. État d'avancement et choix méthodologiques : `docs/`.

## Ingestion des données (Python)

Prérequis : [uv](https://docs.astral.sh/uv/).

```powershell
uv sync                 # installe l'environnement
uv run decarbo all      # télécharge les sources publiques et construit les tables
uv run decarbo check    # contrôles de cohérence sur les tables produites
uv run pytest           # tests
```

Les données téléchargées vont dans `data/raw/` (cache), les tables produites dans
`data/curated/*.parquet` et `data/warehouse.duckdb`. Le dossier `data/` n'est pas versionné.
Le premier run télécharge environ 100 Mo et interroge deux API code par code (Géorisques par code AIOT,
recherche-entreprises par SIRET), soit une quinzaine de minutes. Les runs suivants partent du cache
(30 jours).

Options utiles : `--offline` (cache seul), `--irep-years 2015-2025`, `--skip-georisques`,
`--skip-sirene`, `--skip-ademe`.

Les tables de référence versionnées (TOP 50, filières, fuites de carbone, rattachements manuels) sont dans
[`referentiels/`](referentiels/README.md). Le dossier `prive/` (non versionné) peut contenir des données
internes : elles ne servent qu'à des comparaisons locales et ne sont jamais publiées.

## Modèles SQL testés (dbt + DuckDB)

Une partie des calculs est aussi écrite en SQL avec [dbt](https://docs.getdbt.com/), dans `dbt/`. C'est un
**projet d'apprentissage local, pas une production** : l'appli Shiny et le package R lisent toujours
`data/curated/`, et rien ne dépend de dbt.

```mermaid
flowchart LR
  P["Python<br/>uv run decarbo all"] --> C[("data/curated/*.parquet")]
  C --> R["Package R et appli Shiny"]
  C --> S["staging<br/>stg_sites, stg_emissions, stg_allocations"]
  S --> I["int_site_emissions_yearly<br/>une seule source par site"]
  I --> M["marts<br/>dim_site, fct_site_emissions,<br/>fct_carbon_exposure, agg_region_emissions"]
  M --> D[("data/marts.duckdb")]
```

```powershell
uv run --group dbt dbt build --project-dir dbt --profiles-dir dbt   # après `uv run decarbo all`
```

À lancer depuis la racine du dépôt. Les marts vont dans `data/marts.duckdb`, jamais dans `warehouse.duckdb`,
que l'ingestion Python remplace à chaque run.

| Table | Une ligne par | Règle reprise de |
|---|---|---|
| `dim_site` | site | `add_reference_emissions` (Python) |
| `fct_site_emissions` | site et année | `site_series` (Python) |
| `fct_carbon_exposure` | site ETS et année | `carbon_exposure()` (R) |
| `agg_region_emissions` | région et année | `emission_series()` (R) |

`dbt build` lance 43 tests : clés uniques et non nulles, liens entre tables, valeurs autorisées, émissions
jamais négatives, et égalité avec les séries et l'année de référence calculées en Python.

Comparaison sur les données du 2026-10-28 (faite le 2026-12-31) :

| Calcul existant | Lignes | Total | Écart avec dbt |
|---|---|---|---|
| Séries des sites du périmètre, 2008-2025 (Python) | 10 859 | 1 174,0 Mt | 0 |
| Année de référence 2025, tous les sites (Python) | 1 934 | 67,7 Mt | 0 |
| Émissions par région des sites actifs (R) | 241 | 1 024,4 Mt | 0 |
| Émissions vérifiées moins quotas gratuits (R) | 18 010 | 219,3 Mt | 0 |

**Limites :** l'identification des sites, la filière et le périmètre restent calculés en Python ; dbt les lit
sans les vérifier. Retrouver les mêmes chiffres montre que la règle est bien recopiée, pas que la règle ou la source est
juste. La CI n'utilise que 48 sites réels, extraits par `scripts/make_dbt_sample.py`.

## Orchestration (Airflow)

Un DAG [Airflow](https://airflow.apache.org/) 3.4.1 enchaîne les étapes dans un seul conteneur Docker. Là encore,
c'est un **projet d'apprentissage local, pas une production**.

```mermaid
flowchart LR
  A["ingest<br/>decarbo all --strict"] --> B["validate<br/>decarbo validate"]
  B --> C["dbt_build<br/>dbt build"]
  C --> D["export<br/>decarbo export"]
  D --> E[("data/airflow/export/*.parquet")]
```

```powershell
$env:DECARBO_OFFLINE = "1"   # facultatif : aucun téléchargement, fichiers déjà dans data/airflow/raw
docker compose -f orchestration/compose.yml up -d --build
docker compose -f orchestration/compose.yml exec airflow cat /opt/airflow/simple_auth_manager_passwords.json.generated
docker compose -f orchestration/compose.yml exec airflow airflow dags unpause -y decarbo_pipeline
docker compose -f orchestration/compose.yml stop
```

L'interface est sur <http://127.0.0.1:8080> (utilisateur `admin`), accessible depuis ce PC seulement. Le mot de
passe est créé au premier démarrage et reste dans le volume Docker. **Activer le DAG lance aussitôt l'exécution du dernier mois** : sans cache, elle
télécharge toutes les sources.

- **Pannes :** `ingest` échoue si une source est inaccessible, puis réessaie deux fois. `validate` bloque la suite
  si une table est vide ou si un site est en double ; les anciens exports restent alors en place.
- **Rejeu :** chaque étape remplace ses fichiers en entier, donc relancer n'ajoute aucun doublon.
- **DuckDB** n'accepte qu'un processus en écriture : une seule exécution à la fois (`max_active_runs=1`), une seule
  tâche à la fois, et l'export ouvre la base en lecture seule.
- **Données séparées :** le conteneur écrit dans `data/airflow/`, pas dans les tables lues par l'appli. `prive/` n'est
  ni copié dans l'image, ni monté.

Mesures du 2026-12-31, hors ligne, sur les données du 2026-10-28 (Docker Desktop, Windows 11) :

| Mesure | Valeur |
|---|---|
| Exécution complète du DAG | 34 s, dont 24 s d'ingestion depuis le cache |
| Mémoire du conteneur | 0,9 Gio au repos, 1,4 Gio au plus haut relevé |
| Image Docker | 2,4 Go, dont 1,3 Go pour l'image Airflow officielle |
| Relance | source retirée exprès : deux échecs, puis succès une fois la source remise |
| Rejeu du DAG, puis de `dbt_build` seul | exports identiques octet pour octet |

**Limites :** l'exécution avec téléchargement n'a pas été essayée dans Airflow. SQLite, un seul conteneur et la connexion
simplifiée ne conviennent pas à une production. Personne n'est prévenu en cas d'échec : il faut ouvrir l'interface.

## Analyse et cartes (package R `decarbo`)

Prérequis : R ≥ 4.6. Le package lit `data/curated/*.parquet` et calcule les indicateurs, les trajectoires,
les cartes et les graphiques pour un territoire donné (France, région, département ou zone industrielle).

```powershell
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" -e "renv::restore(lockfile = 'decarbo/renv.lock')"
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" scripts/r_check.R   # documentation, tests, lint
```

Détails, règles métier et calque privé : [`docs/r-package.md`](docs/r-package.md).

## Tableau de bord (Shiny)

```powershell
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" -e "renv::restore(lockfile = 'app/renv.lock')"
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" scripts/run_app.R
```

L'appli compte 8 onglets : synthèse, cartographie (carte interactive et galerie de cartes à
exporter), filières, trajectoires, zones industrielles, réglementation, aides, sources. Pour toute mise en ligne, définir
`DECARBO_PRIVATE=false` afin que `prive/` ne soit jamais lu. Détails : [`docs/app.md`](docs/app.md).

## Sources et licences

Le détail des schémas vérifiés figure dans [`docs/sources.md`](docs/sources.md).

Le code est sous licence [MIT](LICENSE). Les données, y compris l'échantillon `dbt/sample/`, restent sous la
licence de leurs sources : licences, attribution et point à confirmer (Géorisques) sont dans
[`docs/sources.md`](docs/sources.md#licences-et-attributions-des-cinq-sources) ; les polices embarquées sont sous licence OFL (`app/www/fonts/`).
