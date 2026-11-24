# Application Shiny (`app/`)

Tableau de bord interactif, construit sur le package `decarbo` et les tables de `data/curated/`.

## Lancer l'application

```powershell
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" -e "renv::restore(lockfile = 'app/renv.lock')"
$env:DECARBO_BACKGROUND_GPKG = "C:/chemin/vers/ADE-COG-CARTOPLUS_..._FRA-ED2025-01-01.gpkg"  # facultatif
& "C:\Program Files\R\R-4.6.0\bin\Rscript.exe" scripts/run_app.R
```

L'appli s'ouvre sur http://127.0.0.1:3838. En développement, elle charge le package depuis `decarbo/`
(`pkgload::load_all`). Ailleurs, elle utilise le package installé.

| Variable d'environnement | Rôle |
|---|---|
| `DECARBO_DATA_DIR` | dossier des données (`<dir>/curated`), `data/` par défaut |
| `DECARBO_PRIVATE` | `false` : ne jamais lire `prive/`. **Obligatoire pour toute mise en ligne** |
| `DECARBO_BACKGROUND_GPKG` | GeoPackage IGN ADMIN EXPRESS COG CARTOPLUS, fond des cartes statiques. Par défaut, le premier `.gpkg` de `data/fond_carte/` ; sans fichier, les cartes n'ont pas de fond |

## Onglets

Noms courts dans le bandeau (nom complet au survol), qui tient sur une ligne à partir de
1 200 px de large ; en dessous, les onglets se replient dans un menu.

Le territoire (France, région, département ou zone industrielle) et la référence nationale (SNBC 2 en
vigueur ou SNBC 3 provisoire) se choisissent en haut de page, au-dessus de tous les onglets.

| Onglet | Données publiques | En plus, avec le calque privé |
|---|---|---|
| Synthèse | émissions et trajectoire du territoire, carte, écart au plan TOP 50, aides, sites par périmètre, zones industrielles du territoire (un clic en fait le territoire) | nombre de projets, abattement pondéré |
| Cartographie | carte interactive filtrable (périmètre, filière, sites actifs), couleur au choix (périmètre, filière, statut, fuites de carbone, aide ADEME, projet le plus avancé, classe d'émissions, gros émetteurs), étiquettes des plus gros émetteurs, recherche d'un site, tableau ; galerie de 16 cartes statiques classées comme l'outil d'origine (tous les sites, par type, TOP 50 + TOP régional, ETS détaillé, filières, réglementaire), fond IGN, villes repères, échelle, nord, PNG par carte | périmètre interne et PNC dans les popups ; avancement des projets internes ; cartes PNC (taille selon les émissions, taille uniforme) |
| Filières (Filières et secteurs) | émissions par filière, par secteur de l'inventaire territorial ou par zone industrielle | répartition par secteur SECTEN, CITEPA ou bassin internes |
| Trajectoires | écarts par périmètre ; contrats TOP 50 (objectifs 2030 et 2050 face à la baisse observée depuis 2019, courbe par contrat avec sa cible quand l'année de base est connue, avancement, leviers cités, lauréats AO GPID 2025, tableau avec lien PDF) ; plus gros émetteurs | écart restant au plan TOP 50 une fois les projets comptés ; courbe « avec les projets » (pondérée, avec fourchette) ; cible COP régionale (fichier d'objectifs interne) en seconde référence et en chiffre clé quand le territoire est sa région |
| Zones (zones industrielles et ZIBaC) | zones du territoire (lauréats ZIBaC confirmés, émissions, évolution depuis 2019, écart à leur cible), « Voir » en fait le territoire ; pour une zone : chiffres clés, trajectoire face à sa cible propre (ZIBaC Dunkerque) ou à la SNBC, liste des sites | cible interne de `prive/trajectoires.csv` à la place de la cible publique du même nom ; onglet « Impact des projets » de la zone |
| Réglementation | fuites de carbone ; exposition carbone (émissions vérifiées moins quotas gratuits), valorisée à un prix du quota saisi | plans de neutralité climatique |
| Aides (ADEME et Innovation Fund) | aides ADEME rattachées aux sites (par levier, par famille, liste), Innovation Fund | — |
| Projets | (onglet affiché seulement avec le calque privé) | filtres filière, statut, entreprise ; puissance appelée, raccordements, eau, CAPEX engagés ou à confirmer ; baisse de GES pondérée et fourchette ; coût à la tonne (engagés, à confirmer, lauréats comparés aux seuils ADEME) ; nuages coût privé et coût pour l'État, financement par filière ou bassin, mix énergétique, leviers ; registre des projets (bouton « Fiche » vers le projet) et priorisation des sites |
| Sources | journal d'ingestion, couverture par année, rattachement des aides, sources | nombre de sites enrichis et de lignes sans site public (jamais leur contenu) |

Avec le calque privé, un badge « Données internes » s'affiche dans la barre de navigation. Une
capture d'écran de l'appli contient alors des données internes et ne doit pas être diffusée.

## Popups et fiche site

- Un clic sur un site (cartes Synthèse et Sites) ouvre son popup : nom et commune, pastilles (périmètre,
  filière, EU ETS, fuite de carbone, objectif du contrat TOP 50), dernières émissions et écart depuis
  2019, courbe des émissions (avec l'objectif 2030 du contrat quand il porte sur ce seul site), projets
  de décarbonation et lien vers la fiche. Le popup est construit au
  clic (`decarbo::site_popup()`), la carte reste légère.
- La fiche (`app/R/mod_sheet.R`) s'ouvre depuis un projet du popup, le lien « Ouvrir la fiche », le
  bouton « Fiche » du tableau des sites ou un lien direct `?site=<code AIOT>` (par exemple
  http://127.0.0.1:3838/?site=0007000785 pour EQIOM Lumbres). Trois onglets, comme l'outil d'origine :
  le projet choisi, l'entreprise et le site (mini-carte, informations, graphique EU ETS et IREP avec
  l'objectif 2030 du contrat), les
  autres projets du site.
- Projets publics : aides ADEME rattachées au site et subventions Innovation Fund. Projets internes
  (CAPEX, statut, abattement, énergie) : seulement avec le calque privé, jamais les colonnes
  personnelles. Une aide ADEME dont le numéro de convention est celui d'un projet interne n'est montrée
  qu'une fois, dans le projet interne.

## Identité visuelle

- Thème « industriel technique » : gris acier, titres et libellés en capitales condensées, chiffres en
  police à chasse fixe, repères d'angle orange sur les chiffres clés. L'orange signal est réservé à la
  navigation : la couleur des données vient des palettes du package (validées pour le daltonisme). Le
  fond de carte IGN est affiché en gris pour que les points ressortent.
- Les écarts à la cible portent un état (en avance, léger retard, en retard) écrit avec une icône, jamais
  signalé par la couleur seule.
- Polices (SIL Open Font License, fichiers et licences dans `app/www/fonts`) : IBM Plex Sans Condensed
  (titres, libellés, graphiques), Inter (texte), IBM Plex Mono (chiffres). Les cartes statiques
  exportées gardent la police par défaut de R.
- Couleurs et styles : `app/R/theme.R` (thème bslib, thème des graphiques) et `app/www/styles.css`.

## Organisation du code

- `app/app.R` charge le package et les données, enregistre la police, puis lance l'appli.
- `app/R/data.R` : `app_data()` lit les tables une fois au démarrage (quelques milliers de lignes, en
  mémoire). Le calque privé n'est lu que si `DECARBO_PRIVATE` le permet.
- `app/R/ui.R` : `bslib::page_navbar`, un module par onglet (`app/R/mod_*.R`) ; l'onglet Sites réunit
  `mod_maps.R` (carte, tableau, cartes statiques) et `mod_filieres.R`.
- `mod_projects.R` n'est monté que si le calque privé contient des projets (`has_private_projects()`).
- `mod_territory.R` renvoie le contexte partagé : `terr()`, `sites()`, `snbc()` et `go_to()` (changer de
  territoire depuis un onglet).
- `app/R/utils.R` : chiffres clés (`stat()`, `gap_status()`), emplacements de graphiques
  (`chart_block()` et `render_chart()` : titre, sous-titre et source du ggplot affichés en HTML, SVG à la
  largeur de la carte), tableaux.
- Les graphiques viennent du package. Ils utilisent des geoms ggiraph, d'où les infobulles. Les cartes
  statiques sont mises en cache par carte et par territoire (`bindCache`), comme le fond IGN.

## Tests

`scripts/r_check.R app` lance les tests de l'appli (`app/tests/testthat`) puis le lint de `app/`.

- `test-modules.R` et `test-private.R` testent la logique de chaque onglet avec `shiny::testServer`,
  sur des tables Parquet et des Excel synthétiques écrits dans un dossier temporaire.
- `test-utils.R` teste les chiffres clés, les états et le rendu des graphiques (police, titres).
- `test-app.R` est un smoke test dans Chrome (shinytest2) : l'appli démarre et les 6 onglets
  s'affichent sans erreur, pour la France puis pour les Hauts-de-France, puis la fiche s'ouvre depuis
  un lien et depuis `?site=`. Le test est sauté si Chrome est absent.
