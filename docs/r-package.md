# Package R `decarbo`

Analyse et restitution à partir des tables produites par `uv run decarbo all`
(`data/curated/*.parquet`). Fonctions et colonnes en anglais, libellés affichés en français.

## Installation et contrôles

R ≥ 4.6. Les versions des dépendances sont figées dans [`decarbo/renv.lock`](../decarbo/renv.lock)
(Imports, Suggests et outils de développement) :

```powershell
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" -e "renv::restore(lockfile = 'decarbo/renv.lock')"
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" scripts/r_check.R            # document + test + lint + app
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" scripts/r_check.R test       # une seule étape
```

Le lint applique les règles par défaut de lintr, avec des lignes de 100 caractères au plus et des
noms d'objets libres. Le package est chargé avant (`pkgload::load_all`) : sans son namespace,
`object_usage_linter` signale chaque fonction interne comme inconnue. Ce linter est coupé sur `tests/`,
dont les helpers et testthat lui sont invisibles. Les tests n'utilisent que des données synthétiques (`tests/testthat/helper-data.R`).

## Configuration

| Réglage | Rôle |
|---|---|
| option `decarbo.root` | racine du dépôt ; sinon, le package remonte jusqu'au dossier qui contient `referentiels/` |
| variable `DECARBO_DATA_DIR` | dossier des données (`<dir>/curated`) ; vaut `data/` par défaut |
| option `decarbo.background_gpkg` | GPKG IGN ADMIN EXPRESS COG CARTOPLUS (couches `departement`, `region`) pour les cartes statiques |

## Modules

| Fichier | Contenu |
|---|---|
| `data.R` | `read_curated()`, `prepare_sites()` : périmètre en facteur ordonné, dernière émission positive (`ges`, `ges_year`), sans interpolation |
| `territory.R` | `territory(level, code)` avec `france`, `region`, `department` ou `zone` ; `in_territory()`, `territory_bbox()` (outre-mer exclus de la France entière), `territory_zones()` |
| `trajectories.R` | `referentiels/trajectories.csv` (SNBC 2, SNBC 3, plan TOP 50, plafond ETS) ; `target_pct()`, `trajectory_for_perimeter()` |
| `indicators.R` | séries et couverture (sites actifs), `gap_to_target()`, `trajectory_vs_target()`, `contract_progress()`, `carbon_exposure()`, `summary_indicators()` |
| `palettes.R` | couleurs indexées **par nom** (périmètres, filières, drapeaux, vecteurs énergétiques regroupés en 6, financement), validées avec le validateur du guide dataviz |
| `map_specs.R`, `inst/extdata/map_specs.csv` | catalogue déclaratif des 15 cartes statiques, à la place des 18 scripts `carte_*.R` |
| `maps_static.R` | `map_static(sites, spec, terr, background, zone)` : ggplot + fond IGN (`load_background()` : départements, villes repères, noms des départements ; `data/fond_carte/` par défaut), échelle, nord, étiquettes des sites et des villes dans une même couche ggrepel, zoom sur une zone industrielle |
| `maps_leaflet.R` | `map_leaflet()` : tuiles IGN Plan v2, nom au survol, étiquettes, échelle, mini-carte ; `site_popup()` (courbe `sparkline_svg()`, projets, lien vers la fiche) |
| `site_detail.R` | `site_projects()` (ADEME, Innovation Fund, projets internes), `project_stage()`, `site_emissions()` |
| `charts.R` | trajectoire, filières et autres répartitions (`site_groups()`, `chart_breakdown()`), aides, exposition carbone, plus gros émetteurs, avancement des contrats, sites par oui/non (`chart_flag` : fuites de carbone, PNC). Geoms ggiraph : les graphiques s'impriment comme des ggplot ordinaires et deviennent interactifs avec `ggiraph::girafe()` |
| `zones.R` | `zone_trajectory()` (cible propre de la zone, sinon SNBC), `zone_overview()` (zones d'un territoire : émissions, évolution depuis 2019, écart à la cible) |
| `contracts.R` | contrats TOP 50 : `contract_overview()` (un contrat, tous ses sites : objectifs, baisse depuis 2019 et depuis l'année de base), `chart_contract_ambition()`, `chart_contract_trajectories()`, `contract_levers()` (motifs de `levers.csv`), `gpid_laureates()` et `gpid_for_contract()` (lauréats AO GPID 2025, rattachés au contrat, jamais à un site) |
| `projects.R` | règles projets (calque privé uniquement) |
| `project_charts.R` | projets internes : `prepare_projects()` (site, filière publique, bassin interne), `project_financing()`, `project_energy()`, `site_priorities()` et leurs graphiques (`chart_abatement_cost()`, `chart_project_financing()`, `chart_project_energy()`, `chart_project_levers()`). Projets abandonnés exclus ; une aide n'est « attribuée » que si sa situation vaut Lauréat, les autres montants restent « demandés » |
| `private.R` | lecture du calque privé `prive/` |

## Changements par rapport au tableau de bord de stage

- Les globales `depts_hdf`, `bbox_hdf_lonlat`, `zoom_dunkerque_lonlat` et `reperes_zoom_lonlat` sont
  remplacées par l'objet `territory`. Dunkerque devient une zone industrielle comme les autres
  (`referentiels/industrial_zones.csv`).
- Les palettes sont indexées par nom : l'ordre des niveaux ne décale plus les couleurs.
- Quand l'année de référence d'une cible n'est pas observée, la base est recalée sur la première année
  disponible. Le libellé l'indique alors (« base X (année de référence Y non observée) ») et la cible
  n'est pas tracée avant l'année de base.
- Les millésimes manquants restent manquants : pas de report ni d'extrapolation plate.
- Rien n'est jamais réécrit dans les Excel internes (l'ancien `ecrire_excel = TRUE` est supprimé).
- Un bug de complétion des SIRET courts est corrigé dans `normalize_siret()`.
- Projection des projets (`project_projection()`, `roadmap_gap()`) : seuls les projets mis en service
  **après** la dernière année observée sont retirés du niveau observé. L'original retirait aussi les
  projets déjà mis en service, déjà inclus dans les émissions observées (double compte).
- `chart_trajectory(projects =, secondary =)` : marche pondérée par la probabilité de mise en service,
  fourchette (projets certains seuls, tous les projets actifs) et seconde cible (COP régionale).

## Règles métier conservées (couvertes par `test-projects.R` et `test-private.R`)

- Les émissions internes à −1, 0 ou vides valent NA, jamais un zéro réel.
- Le périmètre interne se lit en cascade : la règle « Hors ETS » passe après la règle « ETS ».
- Un coût par tonne d'un groupe se calcule en divisant la somme des montants par la somme de
  l'abattement pondéré, jamais en faisant la moyenne des ratios par projet.
- Le ratio public comparable aux seuils ADEME est aide / (abattement annuel × 20 ans), calculé sur les
  seuls projets lauréats. Les seuils sont la médiane historique de DECARB IND (30 €/t, simple repère) et
  le plafond éliminatoire de DECARB FLASH (80 €/t).
- Seules les aides au statut « lauréat » sont comptées.
- Les projets abandonnés sont exclus de tous les agrégats.
- Un projet est « engagé » s'il est mis en service ou certain, ou s'il a obtenu au moins une aide.
- L'eau est une variation : économies et consommations supplémentaires sont présentées séparément.
- Les probabilités de mise en service (Certain 1, Mis en service 1, Potentiel 0,5, À risque 0,25,
  Abandonné 0) sont une hypothèse de travail, affichée comme telle.

## Calque privé (`prive/`, non versionné, `zone: local`)

`read_private(sites, identifiers)` cherche dans `prive/` le fichier des sites (nom contenant `_site`)
et celui des projets (`_projet`). Si le dossier ou le fichier des sites manque, la fonction renvoie
`NULL` et l'outil fonctionne sur données publiques seules.

- Les colonnes sont repérées par motifs sur les en-têtes normalisés, du plus spécifique au plus
  général, ce qui tolère des variantes de libellé.
- Les sites internes sont rattachés aux sites publics par SIRET, y compris tous les SIRET connus de la
  table `site_identifiers`. Les lignes non rattachées sont renvoyées à part (`unmatched_sites`).
- Les projets sont rattachés d'abord par la référence interne du site, puis par le nom du site, puis par
  leur SIRET. Un projet non rattaché est conservé avec `site_found = FALSE`.
- Les années acceptent une année seule ou un numéro de série Excel (46753 correspond au 1er janvier 2028).
- Les données personnelles (auteur de la mise à jour, contacts DREETS, sectoriel, techno) ne sont jamais
  conservées.
- `prive/trajectoires.csv` (facultatif, mêmes colonnes que `referentiels/trajectories.csv`) : cibles
  internes. Une cible du même nom qu'une cible publique la remplace dans l'appli (`private = TRUE`), par
  exemple `zibac_dunkerque` : phase 2 du dossier DKarbonation (−46 % en 2030, −81 % en 2050 par rapport à
  2019) au lieu de la phase 1 publiée (−30 % en 2030 par rapport à 2020, neutralité en 2050).
- Fichier d'objectifs (nom commençant par `obj`) : seule la cible COP régionale est lue
  (`cop_trajectory()`, première ligne renseignée ; une année cible invraisemblable comme « 20230 » devient
  2030). Elle s'applique à la région où se trouvent les sites internes rattachés.
