"""ETAPE 2 : prédiction de l'attente avec le modèle ML, puis classement et top 3."""
from pathlib import Path

import joblib
import pandas as pd

from filtrage import infos_jour, maintenant

RACINE = Path(__file__).parent
_P = joblib.load(RACINE / "modeles" / "modele_attente.joblib")
_ml = pd.read_csv(RACINE / "final" / "hopitaux_ml.csv", sep=";").set_index("hopital_id")
_STATIQUES = ["nb_lits", "nb_blocs", "nb_lits_reanimation", "nb_medecins", "nb_specialites", "nb_poles_dedies", "urgences_24h",
              "reanimation", "ouvert_dimanche", "ouvert_jours_feries", "lits_estime", "blocs_estime", "medecins_par_lit"]


def predire_attentes(ids, besoin, specialite, niveau_urgence=0, quand=None):
    """Temps d'attente prédit en minutes pour chaque clinique : {hopital_id: minutes}."""
    dt = quand or maintenant()
    c = infos_jour(dt)
    lignes = []
    for hid in ids:
        h = _ml.loc[hid]
        lignes.append({
            "heure": dt.hour, "niveau_urgence": niveau_urgence if besoin == "urgence" else 0,
            "type_besoin_code": _P["types"].index(besoin), "specialite_code": _P["specialites"].index(specialite),
            "mois": c["mois"], "jour_semaine": c["jour_semaine"], "est_weekend": c["est_weekend"], "est_ferie": c["est_ferie"],
            "ramadan": c["ramadan"], "vacances_scolaires": c["vacances_scolaires"], "haute_saison": c["haute_saison"],
            **{k: h[k] for k in _STATIQUES}})
    pred = _P["modele"].predict(pd.DataFrame(lignes)[_P["variables"]])
    return {hid: round(float(p)) for hid, p in zip(ids, pred)}


def top3(candidats, trajets_min, besoin, specialite, niveau_urgence=0, quand=None, n=3):
    """
    candidats   : liste renvoyée par filtrage.filtrer(...)
    trajets_min : {hopital_id: minutes de trajet}, calculé par le binôme (OSRM)
    Retourne les n meilleures cliniques (temps total = trajet + attente), avec toutes les infos pour l'affichage.
    """
    candidats = [c for c in candidats if c["hopital_id"] in trajets_min]
    if not candidats:
        return []
    attentes = predire_attentes([c["hopital_id"] for c in candidats], besoin, specialite, niveau_urgence, quand)
    lignes = []
    for c in candidats:
        hid = c["hopital_id"]
        trajet, attente = round(trajets_min[hid]), attentes[hid]
        lignes.append({**c, "attente_min": attente, "trajet_min": trajet, "total_min": trajet + attente})
    lignes.sort(key=lambda x: x["total_min"])
    proche = min(lignes, key=lambda x: x["trajet_min"])
    top = lignes[:n]
    for i, r in enumerate(top, 1):
        r["rang"] = i
        r["raison"] = f"Temps total estimé {r['total_min']} min : {r['trajet_min']} min de trajet + {r['attente_min']} min d'attente."
        if r["hopital_id"] == proche["hopital_id"]:
            r["raison"] += " C'est aussi la plus proche."
        elif proche["total_min"] > r["total_min"]:
            r["raison"] += f" Plus rapide de {proche['total_min'] - r['total_min']} min que la plus proche ({proche['nom']}), car moins d'attente."
    return top


if __name__ == "__main__":
    from datetime import datetime
    from filtrage import filtrer
    quand = datetime(2026, 12, 15, 10, 0)
    cands = filtrer("urgence", "cardiologie", 2, quand)
    trajets = {"H01": 14, "H02": 20, "H03": 9, "H04": 10, "H05": 7}      # exemple : à remplacer par les durées OSRM du binôme
    for r in top3(cands, trajets, "urgence", "cardiologie", 2, quand):
        print(r["rang"], r["nom"], r["total_min"], "min |", r["raison"])