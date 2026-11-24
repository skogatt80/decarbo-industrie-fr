# decarbo-industrie-fr

Cartographie et suivi de la décarbonation des sites industriels français, construits
**uniquement à partir de données publiques** (EU ETS, IREP, Géorisques, SIRENE, ADEME).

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

L'appli compte 6 onglets : synthèse, sites (carte, filières, cartes à exporter), trajectoires,
réglementation, aides et projets, sources. Pour toute mise en ligne, définir
`DECARBO_PRIVATE=false` afin que `prive/` ne soit jamais lu. Détails : [`docs/app.md`](docs/app.md).

## Sources et licences

Le détail des schémas vérifiés figure dans [`docs/sources.md`](docs/sources.md).
