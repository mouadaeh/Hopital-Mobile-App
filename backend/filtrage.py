"""ETAPE 1 : filtrage par règles (sans ML). Renvoie les cliniques admissibles pour un besoin donné."""
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

import pandas as pd

DATA = Path(__file__).parent / "final"
_lire = lambda nom: pd.read_csv(DATA / nom, sep=";", dtype={"telephone_standard": str, "telephone_urgences": str})

_filtre = _lire("hopitaux_filtre.csv").set_index("hopital_id")
_spec = _lire("hopital_specialite.csv")
_cal = _lire("calendrier.csv")
_cal["date"] = pd.to_datetime(_cal["date"])
_cal = _cal.set_index("date")

# Règles de secours pour les dates absentes de calendrier.csv
FERIES_FIXES = {(1, 1), (1, 11), (1, 14), (5, 1), (7, 30), (8, 14), (8, 20), (8, 21), (10, 31), (11, 6), (11, 18)}
HAUTE_SAISON = [((3, 1), (5, 31)), ((9, 1), (11, 30)), ((12, 20), (12, 31)), ((1, 1), (1, 5))]


def maintenant():
    """Date et heure locales du Maroc (sans fuseau)."""
    return datetime.now(ZoneInfo("Africa/Casablanca")).replace(tzinfo=None)


def infos_jour(dt):
    """Indicateurs du jour : lus dans calendrier.csv si la date y est, sinon calculés (solution de secours) :
    - jours fériés fixes et haute saison : règles exactes ;
    - vacances scolaires : même jour 52 semaines (364 jours) plus tôt, tant que la date n'est pas dans le calendrier ;
    - fêtes religieuses et Ramadan : INCONNUS (0). Prolonger calendrier.csv avec prolonger_calendrier.py."""
    j = pd.Timestamp(dt.date())
    if j in _cal.index:
        return _cal.loc[j]
    md = (dt.month, dt.day)
    ref = j
    while ref not in _cal.index and ref > _cal.index.min():
        ref -= pd.Timedelta(days=364)
    vacances = int(_cal.loc[ref, "vacances_scolaires"]) if ref in _cal.index else 0
    return pd.Series({"mois": dt.month, "jour_semaine": dt.isoweekday(), "est_weekend": int(dt.isoweekday() >= 6),
                      "est_ferie": int(md in FERIES_FIXES), "ramadan": 0, "vacances_scolaires": vacances,
                      "haute_saison": int(any(a <= md <= b for a, b in HAUTE_SAISON))})


def _est_ferie(dt):
    return infos_jour(dt)["est_ferie"] == 1


def _est_ouverte(h, dt):
    if dt.isoweekday() == 7 and h["ouvert_dimanche"] == 0:
        return False
    if _est_ferie(dt) and h["ouvert_jours_feries"] == 0:
        return False
    return h["heure_ouverture"] <= dt.strftime("%H:%M") < h["heure_fermeture"]


def filtrer(besoin, specialite, niveau_urgence=0, quand=None):
    """
    besoin         : "urgence" | "specialite" | "consultation"
    specialite     : une des 18 spécialités (ex. "cardiologie", "medecine_generale")
    niveau_urgence : 1 non urgent, 2 modéré, 3 grave (utile seulement pour "urgence")
    quand          : datetime local ; par défaut maintenant

    Règles : la clinique propose la spécialité ;
             urgence  -> urgences 24h + spécialité disponible aux urgences + (niveau 3 : déchocage ou réanimation) ;
             sinon    -> clinique ouverte (horaires, dimanche, jours fériés).
    Retourne une liste de dictionnaires (vide si aucune clinique ne convient).
    """
    dt = quand or maintenant()
    resultat = []
    for hid, h in _filtre.iterrows():
        s = _spec[(_spec.hopital_id == hid) & (_spec.specialite == specialite)]
        if s.empty:
            continue
        if besoin == "urgence":
            if h["urgences_24h"] != 1 or s.iloc[0]["disponible_urgence"] != 1:
                continue
            if niveau_urgence == 3 and not (h["dechocage_ou_trauma_center"] == 1 or h["reanimation"] == 1):
                continue
        elif not _est_ouverte(h, dt):
            continue
        tel = h["telephone_urgences"] if (besoin == "urgence" and pd.notna(h["telephone_urgences"])) else h["telephone_standard"]
        resultat.append({
            "hopital_id": hid,
            "nom": h["nom_court"],
            "adresse": h["adresse"] if pd.notna(h["adresse"]) else None,
            "quartier": h["quartier"] if pd.notna(h["quartier"]) else None,
            "lat": float(h["lat"]),
            "lon": float(h["lon"]),
            "telephone": tel if pd.notna(tel) else None,
            "position_approximative": bool(h["coord_approx"]),
        })
    return resultat