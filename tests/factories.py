"""Small synthetic files reproducing the real layouts verified in docs/sources.md."""

from __future__ import annotations

import csv
import io
import zipfile
from pathlib import Path

import openpyxl

OHA = "OPERATOR HOLDING ACCOUNT"
EU_HEADER = [
    "REGISTRY_CODE", "IDENTIFIER_IN_REG", "INSTALLATION_NAME", "INSTALLATION_IDENTIFIER",
    "PERMIT_IDENTIFIER", "MAIN_ACTIVITY_TYPE_CODE",
    "ALLOCATION_2025", "ALLOCATION_RESERVE_2025", "ALLOCATION_TRANSITIONAL_2025",
    "ALLOCATION_FEETS_2025", "CH_ALLOCATION_2025", "VERIFIED_EMISSIONS_2025",
    "CH_VERIFIED_EMISSIONS_2025", "ALLOCATION_2024", "VERIFIED_EMISSIONS_2024",
    "ALLOCATION2008", "VERIFIED_EMISSIONS_2008", "ACCOUNT_CLOSURE", "IMO_NUMBER", "ACCOUNT_TYPE",
]  # fmt: skip
NA = "n/a"
EU_ROWS = [
    # Two-digit-zero-stripped permits are AIOT codes; ints mimic cells typed as numbers.
    ["FR", "op", "ArcelorMittal France- Dunkerque", 956, "07000956", 24,
     6569630, 0, 0, NA, NA, 5362700, NA, 6600000, 5900000, 9000000, 8000000, "OPEN", None, OHA],
    ["FR", "op", "ArcelorMittal France- Mardyck", "955", "07000955", 24,
     42755, 0, 0, NA, NA, 62703, NA, 40000, 60000, NA, NA, "OPEN", None, OHA],
    # Two installations sharing one permit -> one site.
    ["FR", "op", "Basse Indre", "555", "06301117", 20,
     15429, NA, NA, NA, NA, 22693, NA, 15000, 21000, NA, NA, "OPEN", None, OHA],
    ["FR", "op", "Basse Indre bis", "207242", "06301117", 20,
     NA, NA, NA, NA, NA, NA, NA, NA, 1000, NA, NA, "01-JUL-24", None, OHA],
    ["FR", "op", "Small excluded site", "300", "05100001", 20,
     NA, NA, NA, NA, NA, "Excluded", NA, NA, "Excluded", NA, NA, "09-SEP-20", None, OHA],
    ["FR", "op", "Odd permit site", "999", "12345-01/01/2012-V1", 20,
     NA, NA, NA, NA, NA, 1000, NA, NA, NA, NA, NA, "OPEN", None, OHA],
    ["FR", "op", "Some airline", "200132", "35097", 10,
     NA, NA, NA, NA, NA, 5000, NA, NA, NA, NA, NA, "OPEN", None,
     "AIRCRAFT OPERATOR HOLDING ACCOUNT"],
    ["DE", "op", "German plant", "1", "DE-1", 20,
     100, NA, NA, NA, NA, 200, NA, NA, NA, NA, NA, "OPEN", None, OHA],
]  # fmt: skip

IREP_ETAB_HEADER = [
    "identifiant", "nom_etablissement", "numero_siret", "adresse", "code_postal", "code_insee",
    "commune", "code_departement", "departement", "code_region", "region", "coordonnees_x",
    "coordonnees_y", "code_epsg", "code_ape", "libelle_ape", "code_eprtr", "libelle_eprtr",
]  # fmt: skip
IREP_ETAB_ROWS = [
    ["0007000956", "ARCELORMITTAL FRANCE", "56209442500468", "Port 3031", "59240", "59271",
     "GRANDE-SYNTHE", "59 ", "NORD", "32", "HAUTS-DE-FRANCE", "2.29364", "51.01", "4326",
     "2410Z", "Sidérurgie", "2.(b)", ""],
    ["0007000794", "VERSALIS FRANCE", "55214685400195", "Route; du Port", "59279", "59183",
     "DUNKERQUE", "59 ", "NORD", "32", "HAUTS-DE-FRANCE", "2.35", "51.03", "4326",
     "2014Z", "Chimie", "4.(a).(i)", ""],
    # Lambert II étendu (EPSG 27572) as found in older archives: central Paris.
    ["0006101975", "OLD SITE", "43425026200012", "Rue X", "75001", "75101", "PARIS",
     "75", "PARIS", "11", "ILE-DE-FRANCE", "600000", "2428000", "27572", "6420Z", "", "", ""],
    ["0005100001", "SMALL SITE", "11111111100011", "Rue Y", "80000", "80021", "AMIENS",
     "80", "SOMME", "32", "HAUTS-DE-FRANCE", "2.3", "49.9", "4326", "1081Z", "", "", ""],
]  # fmt: skip
IREP_EMI_HEADER = [
    "identifiant", "nom_etablissement", "code_postal", "code_insee", "commune",
    "code_departement", "departement", "code_region", "region", "annee_emission", "milieu",
    "polluant", "quantite", "unite",
]  # fmt: skip
CO2_TOTAL = "Dioxyde de carbone (CO2) total (d'origine biomasse et non biomasse)"
CO2_FOSSIL = "Dioxyde de carbone (CO2) d'origine non biomasse"


def _emission(aiot: str, year: int, milieu: str, polluant: str, quantite: str) -> list[str]:
    return [aiot, "x", "", "", "", "", "", "", "", str(year), milieu, polluant, quantite, "kg/an"]


def irep_emission_rows(year: int) -> list[list[str]]:
    return [
        _emission("0007000956", year, "Air", CO2_TOTAL, "5995000000"),
        _emission("0007000956", year, "Air", CO2_FOSSIL, "5990000000"),
        _emission("0007000956", year, "Air", "Méthane (CH4)", "1000"),
        _emission("0007000794", year, "Air", CO2_TOTAL, "522000000"),
        _emission("0006101975", year, "Air", CO2_TOTAL, "< seuil"),
        _emission("0005100001", year, "Eau", CO2_TOTAL, "999999999"),
    ]


def make_eu_workbook(path: Path, rows: list[list] = EU_ROWS) -> Path:
    workbook = openpyxl.Workbook()
    readme = workbook.active
    readme.title = "Read Me"
    readme.append(["Date of Extraction", "2026-04-01"])
    data = workbook.create_sheet("data")
    data.append(['Please see "Read Me" Sheet for explanations'])
    data.append([])
    data.append(EU_HEADER)
    for row in rows:
        data.append(row)
    codes = workbook.create_sheet("activity codes")
    codes.append(["code", "description", "new descriptions aligned"])
    codes.append([10, "Aircraft operator activities", "Aircraft operator activities"])
    codes.append([20, "Combustion installations", "Combustion of fuels"])
    codes.append([24, "Pig iron or steel", "Production of pig iron or steel"])
    workbook.save(path)
    return path


def _csv(header: list[str], rows: list[list[str]]) -> bytes:
    buffer = io.StringIO()
    writer = csv.writer(buffer, delimiter=";", lineterminator="\r\n")
    writer.writerow(header)
    writer.writerows(rows)
    return buffer.getvalue().encode("utf-8")


def make_irep_zip(path: Path, year: int) -> Path:
    with zipfile.ZipFile(path, "w") as archive:
        archive.writestr(f"{year}/etablissements.csv", _csv(IREP_ETAB_HEADER, IREP_ETAB_ROWS))
        archive.writestr(f"{year}/emissions.csv", _csv(IREP_EMI_HEADER, irep_emission_rows(year)))
    return path


SIRENE_ESTABLISHMENTS = {
    "56209442500468": {
        "siret": "56209442500468", "tranche_effectif_salarie": "51",
        "annee_tranche_effectif_salarie": "2024", "etat_administratif": "A",
        "activite_principale": "24.10Z", "activite_principale_naf25": "24.10Y",
        "nom_commercial": None, "commune": "59271", "statut_diffusion_etablissement": "O",
        "latitude": "51.024365111", "longitude": "2.2935632844",
    },
    "55214685400195": {
        "siret": "55214685400195", "tranche_effectif_salarie": "32",
        "annee_tranche_effectif_salarie": None, "etat_administratif": "A",
        "activite_principale": "20.14Z", "activite_principale_naf25": "20.14Y",
        "nom_commercial": None, "commune": "59183", "statut_diffusion_etablissement": "O",
        "latitude": None, "longitude": "[ND]",
    },
}  # fmt: skip


def sirene_answer(query: str) -> dict:
    """recherche-entreprises answer to `q=<siret>` (layout verified 2026-10)."""
    etab = SIRENE_ESTABLISHMENTS.get(query)
    if etab is None:
        return {"results": [], "total_results": 0, "page": 1, "per_page": 1, "total_pages": 0}
    company = {
        "siren": query[:9], "nom_complet": f"COMPANY {query[:9]}",
        "dirigeants": [{"nom": "DOE", "prenoms": "Jane", "type_dirigeant": "personne physique"}],
        "siege": {"siret": query[:9] + "00017"}, "matching_etablissements": [etab],
    }  # fmt: skip
    return {"results": [company], "total_results": 1, "page": 1, "per_page": 1, "total_pages": 1}


ADEME_CSV = (
    "Nom de l attribuant,idAttribuant,dateConvention,referenceDecision,nomBeneficiaire,"
    "idBeneficiaire,objet,dispositifAide,montant,nature,conditionsVersement,"
    "datesPeriodeVersement,idRAE,notificationUE\n"
    "ADEME,38529030900454,2024-11-29,2301D0145,ARCELORMITTAL,56209442500468,"
    '"Biomasse, chaudière",Décarbonation de l\'industrie,1000000.5,aide en numéraire,'
    "Unique,2025-01-01,,NON\n"
    "ADEME,38529030900454,2021-01-22,20PLD0119,HOTEL,34112493100039,Étude solaire,,2645.44,"
    "aide en numéraire,Unique,2022-01-15,,NON\n"
    "ADEME,38529030900454,bad-date,X1,ASSO,123,Objet,,n/a,aide,Unique,,,NON\n"
)
