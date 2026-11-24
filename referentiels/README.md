# Référentiels

Tables de référence versionnées et sourcées ligne par ligne. Elles font partie du code :
`ingest/referentials.py` les valide au démarrage de `decarbo all`, et une table mal formée arrête le run.

| Fichier | Contenu | Source |
|---|---|---|
| `top50.csv` | 58 sites des contrats de transition écologique (« 50 sites industriels »), un code AIOT par site | Contrats PDF de la DGE (13/02/2024), lien dans la colonne `source` |
| `aiot_overrides.csv` | Installations EU ETS sans permis exploitable, rattachées à la main à un code AIOT | Justification dans `reason` (même exploitant et site, émissions identiques…) |
| `filiere_rules.csv` | Règles de filière par activité EU ETS, classe NACE (préfixe) et activité E-PRTR | Nomenclature des 11 filières de l'outil d'origine, complétée (Raffinage, Métaux non ferreux, Énergie, Déchets) |
| `filiere_overrides.csv` | Arbitrages par site quand les règles se trompent | Justification dans `reason` |
| `nace_inventory_sector.csv` | Division NACE → secteur de l'inventaire GES territorial | Libellés du jeu « Émissions de GES annuelles par secteur » (data.gouv) |
| `aid_families.csv` | Famille d'une aide ADEME (motif sur le dispositif, sinon l'objet) | Libellés des dispositifs ADEME |
| `levers.csv` | Leviers de décarbonation cités dans l'objet d'une aide (tous retenus, le premier du fichier = principal) | Mots-clés relevés sur les objets réels |
| `innovation_fund_fr.csv` | 39 projets Innovation Fund en France, rattachés à un site quand la fiche nomme l'usine | Fiche pays CINEA (septembre 2026) |
| `top50_objectives.csv` | Objectifs 2030 et 2050 des 32 contrats TOP 50 | Page 2 des contrats PDF (scans) |
| `gpid_2025.csv` | 7 lauréats de l'appel d'offres « Grands projets industriels de décarbonation » (première édition), montant d'aide, contrats TOP 50 de l'entreprise | Annonce DGE du 12/02/2026 (entreprises nommées, sites non précisés) |
| `industrial_zones.csv` | Zones industrielles (communes INSEE), lauréats ZIBaC confirmés (`zibac`, `zibac_source`), cible propre (`trajectory`) | Annonces France 2030 / ministère de l'Industrie, port de Bordeaux |
| `trajectories.csv` | Cibles en % de l'année de base : SNBC 2 et 3, plan TOP 50, Fit for 55, ZIBaC Dunkerque | Colonne `source`, ligne par ligne |
| `nace_fuite_carbone.csv` | Secteurs exposés aux fuites de carbone (NACE 4 chiffres, produits Prodcom) | Annexe de la Décision déléguée (UE) 2019/708, générée depuis le texte officiel |

## Règles de filière

Ordre d'application : `filiere_overrides.csv`, puis la NACE du site si elle désigne une industrie et que
le SIRET est bien celui de l'usine, puis l'activité EU ETS (sauf « combustion »), puis l'activité E-PRTR
déclarée à l'IREP, puis la NACE quelle qu'elle soit, sinon « Autre ».

- Préfixes NACE en chiffres seuls (`2352` pour 23.52Z) ; la règle la plus longue l'emporte.
- Codes E-PRTR au format `8.b.ii.` (terminés par un point, pour que `3.c.i.` ne couvre pas `3.c.iii.`).

## Motifs (aides)

Expressions régulières (moteur Rust de polars) appliquées au texte en minuscules, sans accents, la ponctuation
remplacée par des espaces (« oxy-fuel » devient « oxy fuel »). Mettre entre guillemets un motif qui contient une
virgule (ex. `.{0,30}`).

## Maintenance

- `decarbo check` compte les sites où la NACE et l'activité ETS désignent des filières différentes et où
  la NACE l'a emporté (`filiere_conflict`). Après une mise à jour des données, revoir les nouveaux cas et
  ajouter une ligne à `filiere_overrides.csv` quand l'activité ETS est la bonne (ex. usines Placoplatre
  rattachées à la NACE ciment du groupe).
- Une installation ETS qui reste en `eutl-<id>` n'a pas de code AIOT : la rattacher dans
  `aiot_overrides.csv` si l'IREP ou Géorisques permettent de l'identifier sans ambiguïté.
- `top50.csv` : une ligne par site ; vérifier le code AIOT dans la table `sites` (nom, commune).
