"""Prolonge calendrier.csv avec de nouvelles années.   Usage : python prolonger_calendrier.py 2027 [2028 ...]
Jours fixes et haute saison : calculés. Fêtes religieuses et Ramadan : ESTIMÉS (écart possible de 1 jour),
à corriger avec les annonces officielles via CONFIRME. Vacances scolaires : à saisir dans VACANCES (calendrier du ministère).
Dépendance : pip install convertdate"""
import sys
from datetime import date, timedelta
from pathlib import Path

import pandas as pd
from convertdate import islamic

FICHIER = Path(__file__).parent / "final" / "calendrier.csv"

FERIES_FIXES = {(1, 1): "Nouvel An", (1, 11): "Manifeste de l'Indépendance", (1, 14): "Nouvel An amazigh", (5, 1): "Fête du Travail",
                (7, 30): "Fête du Trône", (8, 14): "Récupération de Oued Eddahab", (8, 20): "Révolution du Roi et du Peuple",
                (8, 21): "Fête de la Jeunesse", (10, 31): "Fête de l'Unité", (11, 6): "Marche Verte", (11, 18): "Fête de l'Indépendance"}
HAUTE_SAISON = [((3, 1), (5, 31)), ((9, 1), (11, 30)), ((12, 20), (12, 31)), ((1, 1), (1, 5))]   # hypothèse du projet

# Vacances scolaires (début, fin) : intermédiaires 2026-2027 officielles (Le Matin, 08/07/2026) ; l'été est une HYPOTHÈSE.
# Ajouter les périodes des années suivantes dès que le ministère les publie.
VACANCES = [("2027-01-24", "2027-01-31"), ("2027-03-21", "2027-03-28"), ("2027-05-09", "2027-05-16"), ("2027-07-01", "2027-08-31")]

# Dates confirmées par les annonces officielles (Habous), qui remplacent l'estimation. Exemple :
# CONFIRME = {("ramadan", 2027): date(2027, 2, 9), ("fitr", 2027): date(2027, 3, 11)}
# Clés possibles : "ramadan", "fitr", "adha", "moharram", "mawlid"
CONFIRME = {}


def _g(h, m, d):
    return date(*islamic.to_gregorian(h, m, d))


def _evenements(h):
    """Dates grégoriennes des événements de l'année hégirienne h, avec les dates confirmées (CONFIRME) qui remplacent l'estimation."""
    ev = {"ramadan": _g(h, 9, 1), "fitr": _g(h, 10, 1), "adha": _g(h, 12, 10), "moharram": _g(h, 1, 1), "mawlid": _g(h, 3, 12)}
    for cle in ev:
        ev[cle] = CONFIRME.get((cle, ev[cle].year), ev[cle])
    return ev


def religieux(debut, fin):
    """({date: nom} des jours fériés religieux, [(début, fin) des Ramadans]) entre deux dates."""
    h0 = islamic.from_gregorian(debut.year, 1, 1)[0]
    h1 = islamic.from_gregorian(fin.year, 12, 31)[0]
    feries, ramadans = {}, []
    for h in range(h0 - 1, h1 + 2):
        ev = _evenements(h)
        f, a = ev["fitr"], ev["adha"]
        feries.update({f: "Aïd Al Fitr (1er Chaoual)", f + timedelta(1): "Aïd Al Fitr (2e Chaoual)",
                       a: "Aïd Al Adha (10 Dhou Al Hijja)", a + timedelta(1): "Aïd Al Adha (11 Dhou Al Hijja)",
                       ev["moharram"]: f"1er Moharram {h}", ev["mawlid"]: "Aïd Al Mawlid"})
        ramadans.append((ev["ramadan"], f - timedelta(1)))
    return feries, ramadans


def generer(debut, fin):
    lignes = []
    fetes, ram = religieux(debut, fin)
    vac = [(date.fromisoformat(a), date.fromisoformat(b)) for a, b in VACANCES]
    d = debut
    while d <= fin:
        md = (d.month, d.day)
        nom = FERIES_FIXES.get(md) or fetes.get(d) or ""
        iso = d.isocalendar()
        lignes.append({
            "date": d.isoformat(), "annee": d.year, "mois": d.month, "jour": d.day, "jour_semaine": d.isoweekday(),
            "semaine_annee": iso[1], "est_weekend": int(d.isoweekday() >= 6), "est_ferie": int(bool(nom)), "nom_ferie": nom,
            "ramadan": int(any(a <= d <= b for a, b in ram)),
            "vacances_scolaires": int(any(a <= d <= b for a, b in vac)),
            "haute_saison": int(any(a <= md <= b for a, b in HAUTE_SAISON)),
        })
        d += timedelta(1)
    return pd.DataFrame(lignes)


if __name__ == "__main__":
    annees = [int(a) for a in sys.argv[1:]]
    nouveau = generer(date(min(annees), 1, 1), date(max(annees), 12, 31))
    ancien = pd.read_csv(FICHIER, sep=";", keep_default_na=False)
    nouveau = nouveau[~nouveau["date"].isin(ancien["date"])]
    tout = pd.concat([ancien, nouveau]).sort_values("date")
    tout.to_csv(FICHIER, sep=";", index=False, encoding="utf-8")
    print(f"{len(nouveau)} jours ajoutés ; calendrier : {tout['date'].min()} -> {tout['date'].max()}")
    print("Jours fériés religieux ESTIMÉS (à confirmer avec le ministère des Habous) :")
    for _, r in nouveau[nouveau.est_ferie.eq(1)].iterrows():
        if r["nom_ferie"] not in FERIES_FIXES.values():
            print("  ", r["date"], r["nom_ferie"])
    ram = nouveau[nouveau.ramadan.eq(1)]
    if len(ram):
        print("   Ramadan estimé :", ram["date"].min(), "->", ram["date"].max())