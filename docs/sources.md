# Sources publiques — schémas vérifiés (Phase 0)

*Vérifié le 28/10/2026 par téléchargement d'échantillons. Chaque section indique : accès, format,
clés, pièges rencontrés, décision.*

## Synthèse : la clé de jointure est le code AIOT

```
EU Registry (PERMIT_IDENTIFIER, 8 chiffres) ──zfill(10)──► code AIOT ◄── IREP (identifiant)
                                                             │       ◄── Géorisques ICPE (codeAIOT)
                                                             ▼
                                                    SIRET (IREP numero_siret, Géorisques siret)
                                                             │
                              ┌──────────────────────────────┴──────┐
                              ▼                                     ▼
                   SIRENE via recherche-entreprises           ADEME aides
                   (effectif, NAF, état, coord.)              (idBeneficiaire)
```

- **Clé d'un site = code AIOT** (installation classée), pas le SIRET : un même SIRET peut porter
  plusieurs installations (ex. Dunkerque : deux AIOT de terminaux pétroliers avec le SIRET `80104464500027`).
- Pour la France, l'appariement EUTL ↔ IREP par **identifiant exact** couvre **910 / 982 installations fixes
  actives (92,7 %)**. Il remplace le rayon de 3 km de l'ancien code. Les 72 restantes passent par Géorisques
  (AIOT → SIRET), puis par le score nom + code postal + distance, puis par `matching_overrides.csv`.
- Exemples : ArcelorMittal Dunkerque `07000956` ↔ AIOT `0007000956` ↔ SIRET `56209442500468` ;
  Versalis `07000794` ↔ `0007000794` ↔ `55214685400195`.

---

## Licences et attributions des cinq sources

*Pages consultées le 31/12/2026. Ce relevé n'est pas un avis juridique.*

| Source | Producteur | Licence trouvée | Obligation | Où c'est écrit |
|---|---|---|---|---|
| EU ETS (registre de l'Union) | Commission européenne, DG CLIMA | CC BY 4.0, sauf indication contraire | Citer la source et signaler les modifications | [Mentions légales de la Commission](https://commission.europa.eu/legal-notice_en), liées en bas de la [page du registre](https://climate.ec.europa.eu/eu-action/carbon-markets/eu-emissions-trading-system-eu-ets/union-registry_en). Le fichier lui-même n'en indique aucune |
| IREP | Ministère de la Transition écologique | Licence Ouverte (Etalab), première version | Citer la source et la date de mise à jour | [Fiche data.gouv.fr du ministère](https://www.data.gouv.fr/datasets/registre-francais-des-emissions-polluantes), [texte](https://www.etalab.gouv.fr/wp-content/uploads/2014/05/Licence_Ouverte.pdf). La fiche date de 2021 ; les millésimes suivants viennent du même serveur |
| Géorisques, API ICPE | Ministère et BRGM | **Non confirmée** | À confirmer | La [fiche de l'API](https://www.data.gouv.fr/dataservices/api-georisques) n'indique pas de licence, et le site georisques.gouv.fr est fermé du 31/12/2026 au 04/01/2027 |
| SIRENE | Insee | Licence Ouverte 2.0 pour la base | Citer la source et la date de mise à jour | [Fiche data.gouv.fr de l'Insee](https://www.data.gouv.fr/datasets/base-sirene-des-entreprises-et-de-leurs-etablissements-siren-siret), [texte](https://github.com/etalab/licence-ouverte/blob/master/LO.md). L'[API utilisée](https://recherche-entreprises.api.gouv.fr/openapi.json) (DINUM) ne donne pas de licence propre aux données : elle affiche une licence MIT, sans préciser ce qu'elle couvre |
| Aides ADEME | ADEME | Licence Ouverte 2.0 | Citer la source et la date de mise à jour | [Fiche data.gouv.fr de l'ADEME](https://www.data.gouv.fr/datasets/les-aides-financieres-de-lademe-1) |

**Attribution des données publiées dans ce dépôt** (échantillon `dbt/sample/`, référentiels, captures d'écran) :

> Sources : Commission européenne, registre de l'Union EU ETS (extraction du 01/04/2026, CC BY 4.0) ; ministère de la
> Transition écologique, IREP (millésimes 2008 à 2025) et Géorisques ; Insee, base Sirene ; ADEME, aides
> financières. Données téléchargées le 28/10/2026, puis modifiées : filtrées, reliées par site, agrégées et classées
> par filière et par périmètre. Aucun de ces organismes n'a validé ce travail.

**Échantillon de 48 sites (`dbt/sample/`) :** il contient des noms d'établissements, leur localisation et leurs émissions,
sans nom de personne ni coordonnées de contact. EU ETS et IREP en autorisent la publication avec l'attribution ci-dessus. **À
confirmer :** l'identité et la position de deux sites (`0003205118` et `0003105453`) viennent de Géorisques.

**Non vérifié ici :** les conditions des documents recopiés dans `referentiels/` (contrats TOP 50, Innovation Fund, GPID,
trajectoires). La licence du fond de carte IGN est indiquée au § 10.

---

## 1. EU ETS — fichiers officiels de la Commission ✅ (source primaire ETS)

- **Page** : https://climate.ec.europa.eu/eu-action/carbon-markets/eu-emissions-trading-system-eu-ets/union-registry_en
- **Fichiers** :
  - `verified_emissions_<N>_en.xlsx`, publié chaque début avril (2025 publié le 09/04/2026) ;
  - `compliance_<N>_code_en.xlsx`, publié en octobre.
  - Les liens sont des `/document/download/<uuid>_en?filename=…` : il faut les **résoudre en parsant la page**,
    pas les coder en dur.
- **Structure** : feuille `data`, en-tête à la **ligne 3** (lignes 1-2 = notice), 18 995 lignes UE, 85 colonnes.
  - Identifiants : `REGISTRY_CODE` (FR…), `INSTALLATION_NAME`, `INSTALLATION_IDENTIFIER` (= id euets `FR_<n>`),
    `PERMIT_IDENTIFIER`, `MAIN_ACTIVITY_TYPE_CODE` (table dans la feuille `activity codes`).
  - Par année : `VERIFIED_EMISSIONS_<année>` et `ALLOCATION_<année>` (+ `_RESERVE`, `_TRANSITIONAL`) de **2008 à 2025**.
  - Statut : `ACCOUNT_CLOSURE` (`OPEN` ou une date), `ACCOUNT_TYPE`.
- **Valeurs non numériques** : `n/a` (pas d'allocation ou d'émission), `Excluded`.
- **France** : 1 759 lignes, dont 281 aviation (code 10) et 139 maritime (code 50) à exclure.
  - 2025 : 898 lignes ont une émission vérifiée numérique (51,2 Mt), dont 48 opérateurs maritimes (1,1 Mt).
    **Installations fixes : 850, pour 50,1 Mt** (valeur de contrôle de `decarbo check`).
  - Format du `PERMIT_IDENTIFIER` : 8 chiffres pour 1 289 lignes, 9 ou 10 chiffres pour 33 ; le reste concerne l'aviation.
- **2005-2007** (base « Fit for 55 » 2005) : rapports Phase I par pays (`fin_fr_en.xls`), même page.
- **Décision** : c'est la source primaire des émissions ETS et des allocations gratuites.
  L'API euets.info (AWS, non documentée) est gardée en **repli seulement**.
  - Elle répond avec un body base64 + **zlib** (et non gzip, contrairement à ce qu'indiquait l'ancien code).
  - `/installations` renvoie 19 624 installations (2 006 FR) avec `address` (contient le code postal),
    `nace_id` et les coordonnées Google. Il n'y a **pas** d'identifiant de permis.

## 2. IREP (Géorisques) ✅

- **Accès** : `https://files.georisques.fr/irep/<année>.zip`. Le **millésime 2025 est disponible** (mis à jour le 16/09/2026).
- **Contenu du ZIP** : `<année>/etablissements.csv`, `emissions.csv`, `Prelevements.csv`, `rejets.csv`, plus des
  fichiers déchets. Séparateur `;`, **encodage UTF-8** (l'ancien code lisait en latin1 : erreur).
- **etablissements** (2024 : 13 507 lignes) : `identifiant` (= **code AIOT**, 10 chiffres), `nom_etablissement`,
  `numero_siret` (**rempli à 100 %**), `adresse`, `code_postal`, `code_insee`, `code_departement`,
  `code_region`, `coordonnees_x/y` + `code_epsg` (100 % en 4326), `code_ape`, `code_eprtr`.
- **emissions** : `identifiant`, `annee_emission`, `milieu`, `polluant`, `quantite`, `unite` (`kg/an`).
  - `quantite` peut valoir **`< seuil`** (texte) : le traiter comme NA, pas comme 0.
  - CO₂ : on retient `Dioxyde de carbone (CO2) total (d'origine biomasse et non biomasse)` ; la variante
    `… d'origine non biomasse` donne la part fossile.
- **Seuil de publication du CO₂ : 10 kt/an** (minimum observé : 10 100 t), et non 100 kt comme le supposait l'ancien code.
  Valeurs arrondies à 3 chiffres significatifs.
- **Couverture 2024** : 866 établissements avec un CO₂ total chiffré en France, dont **122 en Hauts-de-France pour 17,0 Mt**.
- **Prelevements** : prélèvements d'eau par origine (souterraine, surface, réseau, mer), en m³/an.

## 3. Géorisques — API ICPE ✅

- `https://georisques.gouv.fr/api/v1/installations_classees?code_insee=<insee>&page=<n>&page_size=100`
  (fonctionne aussi avec `departement=`).
- Champs utiles : `codeAIOT`, `siret`, `raisonSociale`, adresse, `codeInsee`, `longitude/latitude`
  (+ `coordonneeX/YAIOT` en EPSG:2154), `regime`, `ied`, `statutSeveso`, `etatActivite`, `industrie`,
  `rubriques[]`, `inspections[]` (liens vers les rapports PDF), `date_maj`.
- **Décision** : sert de référentiel AIOT ↔ SIRET pour les installations ETS absentes de l'IREP, et apporte
  les attributs réglementaires (IED, Seveso, régime). Interrogation **par code AIOT** (`codeAIOT=`, ~1 900 codes,
  ~1 s par appel), une réponse JSON en cache par code.
- **Piège** : l'API coupe la connexion sans répondre quand le client demande une réponse compressée
  (`Accept-Encoding: gzip`, défaut de httpx ; curl ne le fait pas). Il faut envoyer `Accept-Encoding: identity`.

## 4. SIRENE (INSEE) ✅ — via l'API recherche-entreprises

- **Accès retenu** : `https://recherche-entreprises.api.gouv.fr/search?q=<siret>&per_page=1` (sans clé,
  7 appels/s max, ~1 s par appel). L'établissement est dans `results[0].matching_etablissements[]` :
  on exige `siret` identique, sans repli sur le siège.
- Champs utiles de l'établissement : `tranche_effectif_salarie` (code INSEE, ex. `51` = 2 000-4 999),
  `annee_tranche_effectif_salarie`, `etat_administratif` (A/F), `activite_principale` (NAF rév. 2),
  `activite_principale_naf25` (NAF 2025), `latitude`/`longitude` (WGS84, texte), `commune` (code INSEE),
  `nom_commercial`, `statut_diffusion_etablissement`. Société : `nom_complet`.
- La réponse contient aussi `dirigeants` (données personnelles) : **on ne la met pas en cache telle quelle**,
  seul l'établissement apparié et le nom de la société sont conservés.
- **Écarté : le stock Parquet mensuel** (dataset `base-sirene-des-entreprises-et-de-leurs-etablissements-siren-siret`,
  ressource « StockEtablissement », 2,2 Go, trié par SIRET, 358 row groups).
  - Requête distante DuckDB (httpfs) : 18 s pour 3 SIRET, mais les ~1 800 SIRET des sites touchent 292 row groups,
    et la requête finit en timeout.
  - Téléchargement complet : ~100 Ko/s mesurés vers static.data.gouv.fr (28/10/2026), soit plusieurs heures.
  - À reconsidérer si le nombre de SIRET explose (ex. tous les bénéficiaires d'aides) : téléchargement
    avec reprise (le serveur accepte les `Range`).

## 5. ADEME — aides financières ✅

- Dataset data.gouv `les-aides-financieres-de-lademe-1`, CSV UTF-8 (11 Mo), séparateur `,`.
  Ressource : `https://www.data.gouv.fr/api/1/datasets/r/a514049e-6213-4b7e-81e2-5443fb7cd375`.
- **40 131 aides**, conventions du 22/01/2021 au 23/10/2026.
- Colonnes : `dateConvention`, `referenceDecision` (**= n° de convention**, ex. `2301D0145`), `nomBeneficiaire`,
  `idBeneficiaire` (**SIRET**, 14 chiffres dans 99 % des cas), `objet` (texte libre), `dispositifAide`
  (ex. « Décarbonation de l'industrie », « BCIAT 2021 », « AAP DECARB IND », « Biomasse Chaleur pour
  l'Industrie »), `montant` (€), `nature`, `datesPeriodeVersement`, `notificationUE`.
- `referenceDecision` n'est **pas** unique : une convention peut avoir plusieurs bénéficiaires (7 612 lignes).
  Une aide = une ligne, identifiée par `aid_id` (référence + empreinte de la ligne).
- **Rattachement aux sites** (Phase 3, `ingest/build/aids.py`), sur les sites industriels seulement, dans
  l'ordre : commune du site citée dans `objet`, SIRET du site (sauf si SIRENE place l'établissement
  bénéficiaire ailleurs : SIRET de siège), localisation SIRENE de l'établissement bénéficiaire, site unique de
  l'entreprise. Sinon l'aide reste au niveau de l'entreprise, sans répartition entre ses sites.
  - Pourquoi la commune d'abord : un groupe dont le siège est une usine (ex. Roquette à Lestrem) signe avec le
    SIRET du siège des aides destinées à ses autres sites.
  - Pourquoi pas les collectivités ni les énergéticiens : leur SIRET de siège est souvent celui d'une
    chaufferie ou d'un incinérateur, alors que leurs aides financent des projets ailleurs.
- Classement : famille de dispositif et leviers par mots-clés (`referentiels/aid_families.csv`, `levers.csv`).
  79 % du montant des aides « Décarbonation de l'industrie » ont un levier (oct. 2026).
- **Limite** : pas de tonnes évitées par aide, donc pas de ratio €/t public à partir de l'ADEME.

## 6. Inventaire territorial GES (Ecolab / data.gouv) 🟡

- Dataset `emissions-de-gaz-a-effet-de-serre-annuelles-par-secteur`, avec 4 ressources : **région, département,
  EPCI, commune** (la commune pèse 43 Mo). URLs datées, à résoudre dynamiquement.
- Colonnes : `date_mesure`, `geocode_<niveau>`, `libelle_<niveau>`, `secteur` (Agriculture, Déchets, Energie,
  Industrie hors Energie, Résidentiel, Tertiaire, Transports), `valeur` (tCO₂e).
- **Trois millésimes seulement : 2016, 2018, 2021.** C'est un dénominateur territorial
  (part du périmètre dans l'industrie du territoire), **pas** une série longue.
- **Correction du plan** : il n'y a pas de série 1990+ régionale ici. Pour la base SNBC 1990 ou 2015,
  il faudra soit le SECTEN national (CITEPA), soit les observatoires régionaux. À défaut, on garde le rebasage
  explicitement signalé.

## 7. Agence ORE — consommations électricité/gaz 🟡

- Dataset `consommation-annuelle-delectricite-et-gaz-par-commune` (2011-2024, CSV de 839 Mo).
  Existe aussi par EPCI, région et IRIS.
- **Décision** : contexte énergétique par territoire, en Phase 3, via les fichiers EPCI ou région, plus légers.

## 8. TOP 50 — contrats de transition écologique ✅ (extraction manuelle)

- Page DGE (publiée le 13/02/2024) : **32 PDF de contrats** + 6 feuilles de route sectorielles.
  Pas de liste structurée des 50 sites. Les PDF sont **scannés** (pas de couche texte).
- **Fait** : `referentiels/top50.csv`, **58 sites** (les contrats multi-sites en couvrent plusieurs), chacun
  rattaché à son code AIOT avec le lien du PDF. Sites lus sur la page DGE et sur la page de garde des contrats.
- **Objectifs** (Phase 3) : `referentiels/top50_objectives.csv`, une ligne par contrat (32), lue en page 2 des
  scans : périmètre d'émissions, année de base (seulement 9 contrats la donnent : 2015), objectifs 2030 et 2050
  en scénario central et ambitieux, leviers cités. Un objectif vaut pour tout le périmètre du contrat
  (parfois plusieurs sites) : il est recopié sur chaque site, jamais réparti.
- Lecture dans l'appli (onglet Trajectoires) : la baisse observée est calculée depuis 2019, référence du
  plan national (le Gouvernement annonce −30 % depuis 2019 pour les 50 sites), sur tous les sites du
  contrat ; l'avancement face au chemin vers 2030 seulement pour les 9 contrats qui donnent leur base.
- AO « Grands projets industriels de décarbonation » 2025 : `referentiels/gpid_2025.csv`, 7 lauréats
  (1 626 M€), annonce DGE du 12/02/2026
  (https://www.entreprises.gouv.fr/la-dge/actualites/sept-projets-laureats-de-lappel-doffres-grands-projets-industriels-de).
  L'annonce nomme des entreprises, pas des sites : 5 ont un contrat TOP 50 (Aluminium Dunkerque, Vicat,
  Heidelberg Materials, Ineos Naptachimie, Holcim) et sont rattachées au contrat ; pour Vicat (trois
  contrats), Heidelberg et Holcim (multi-sites), le site aidé n'est pas connu.

## 9. EU Innovation Fund ✅ (transcription)

- Pas de fichier stable : le tableau de bord CINEA est interactif. La **fiche pays France** (PDF,
  https://ec.europa.eu/assets/cinea/country_factsheets/innovation_fund/INNOVFUND_France.pdf, état septembre 2026)
  liste les 39 projets soutenus en France : titre, secteur, participants, émissions évitées attendues sur
  10 ans, subvention.
- **Fait** : `referentiels/innovation_fund_fr.csv`, contrôlé sur les totaux de la fiche (138 181 269 t, 2 087,7 M€
  hors projet multi-pays NEMO, qui figure en italique dans la fiche). 8 projets rattachés à un site de la base
  quand la fiche nomme l'usine (K6 Lumbres, CalCC Réty, CarboClearTech Martres-Tolosane, VAIA Montalieu,
  AirvaultGoCO2, ACCEPT Billy-Berclau, GALLICAM Sandouville, ReSTart Tartas).
- Seul ratio coût/tonne public : subvention / émissions évitées sur 10 ans (horizon de l'Innovation Fund, à
  ne pas comparer aux 20 ans retenus pour les appels à projets ADEME).

## 10. Référentiels (Phase 2) — voir `referentiels/README.md`

- Fuites de carbone : annexe de la Décision déléguée (UE) 2019/708, générée depuis le texte officiel
  (Office des publications, `publications.europa.eu/resource/celex/32019D0708` ; EUR-Lex bloque les
  requêtes automatiques) → `nace_fuite_carbone.csv` (50 classes NACE, 13 produits Prodcom).
- Filières : règles NACE, activité EU ETS et activité E-PRTR → `filiere_rules.csv` (les 11 filières de
  l'outil d'origine, plus Raffinage, Métaux non ferreux, Énergie, Déchets) ; arbitrages par site dans
  `filiere_overrides.csv`.
- Secteur de l'inventaire territorial : le jeu « Émissions de GES annuelles par secteur » (Ecolab,
  data.gouv) ne distingue que 7 secteurs (`Industrie hors Energie`, `Energie`, `Déchets`, …) → table
  NACE → secteur `nace_inventory_sector.csv`. Pas de sous-secteur SECTEN au niveau territorial.
- Zones industrielles et ZIBaC : `industrial_zones.csv` (communes INSEE de chaque zone). `zibac = true`
  seulement pour les lauréats confirmés par une annonce publique (`zibac_source`) : Dunkerque et Fos-sur-Mer
  (janvier 2023), Le Havre (avril 2023), Loire Estuaire (juillet 2023), Bassens-Ambès (2024). D'autres zones
  citées comme lauréates (Lacq, Carling-Saint-Avold, Strasbourg, Chalampé, Lyon) n'ont pas pu être
  vérifiées sur une page officielle : elles restent à `false`.
- Cible ZIBaC Dunkerque publiée : −30 % en 2030 (réf. 2020), neutralité carbone en 2050
  (`trajectories.csv`, `zibac_dunkerque`, source : page ZIBaC de Dunkerque l'Énergie Créative).
- Fond de carte : ADMIN EXPRESS COG CARTO PLUS **France entière** (GPKG, édition 2025, licence ouverte
  Etalab 2.0), copié de `carto-decarbo-hdf/fond_carte/` dans `data/fond_carte/` (hors Git), où l'appli le
  trouve sans configuration. Couches lues : `departement`, `chef_lieu_de_region`,
  `chef_lieu_d_arrondissement`, `commune` (villes repères d'une zone).

## Contrôles de cohérence retenus pour les phases suivantes

| Contrôle | Valeur de référence |
|---|---|
| Total des émissions vérifiées 2025 des installations fixes FR (hors codes 10/50) | 50,1 Mt, 850 installations (fichier UE) |
| Établissements IREP 2024 avec CO₂ chiffré, HDF | 122 (17,0 Mt) |
| Installations ETS actives HDF appariées par AIOT | 131 |

Les effectifs de l'Excel interne (périmètres, filières) ne sont **pas** publiés : ils restent dans
`prive/references_hdf.json`, et `decarbo check` les compare en local quand le fichier existe.
