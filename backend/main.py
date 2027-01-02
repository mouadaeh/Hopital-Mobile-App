"""API Smart Hospital Finder : filtrage par règles + prédiction de l'attente (Random Forest) + top 3."""
from datetime import datetime
from enum import Enum
from typing import List, Optional
from zoneinfo import ZoneInfo

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field

from filtrage import filtrer
from modele import top3

DESCRIPTION = """
Recommande **les 3 meilleures cliniques privées de Marrakech**, pas seulement la plus proche.

**Flux en 2 appels**
1. `POST /filtrer` : cliniques admissibles (règles sans ML) avec leurs coordonnées GPS.
2. L'application calcule le **trajet** (OSRM) vers chacune et envoie les durées à `POST /top3`.
3. `POST /top3` prédit l'**attente** de chaque clinique (Random Forest), classe par
   `temps total = trajet + attente` et renvoie le top 3 avec la raison du choix.

**Niveaux d'urgence** : 1 = non urgent, 2 = modéré, 3 = grave (hypothèse de travail).

> Les temps d'attente sont **simulés** (projet pédagogique). En cas d'urgence vitale, appelez le **15** (SAMU).
"""

app = FastAPI(
    title="Smart Hospital Finder API",
    version="1.0.0",
    description=DESCRIPTION,
    openapi_tags=[
        {"name": "Recommandation", "description": "Filtrage des cliniques et top 3."},
        {"name": "Référentiels", "description": "Valeurs acceptées par l'API."},
        {"name": "Supervision", "description": "État du service."},
    ],
)
app.add_middleware(CORSMiddleware, allow_origins=["*"], allow_methods=["*"], allow_headers=["*"])

AVERTISSEMENT = "Temps d'attente SIMULÉS (projet pédagogique), pas des mesures réelles. En cas d'urgence vitale, appelez le 15."


class Besoin(str, Enum):
    urgence = "urgence"
    specialite = "specialite"
    consultation = "consultation"


class Specialite(str, Enum):
    medecine_generale = "medecine_generale"
    cardiologie = "cardiologie"
    pediatrie = "pediatrie"
    gynecologie_obstetrique = "gynecologie_obstetrique"
    orthopedie_traumatologie = "orthopedie_traumatologie"
    chirurgie_generale = "chirurgie_generale"
    neurologie = "neurologie"
    neurochirurgie = "neurochirurgie"
    ophtalmologie = "ophtalmologie"
    orl = "orl"
    urologie = "urologie"
    nephrologie = "nephrologie"
    pneumologie = "pneumologie"
    oncologie = "oncologie"
    gastro_enterologie = "gastro_enterologie"
    medecine_interne = "medecine_interne"
    psychiatrie = "psychiatrie"
    rhumatologie = "rhumatologie"


class Demande(BaseModel):
    besoin: Besoin = Field(..., description="Type de besoin.", examples=["urgence"])
    specialite: Specialite = Field(Specialite.medecine_generale, description="Spécialité recherchée.", examples=["cardiologie"])
    niveau_urgence: int = Field(0, ge=0, le=3, description="1 non urgent, 2 modéré, 3 grave. Ignoré si le besoin n'est pas une urgence.",
                                examples=[2])
    quand: Optional[datetime] = Field(None, description="Date et heure locales (Maroc), format ISO 8601. Par défaut : maintenant.",
                                      examples=["2026-12-15T10:00:00"])


class Clinique(BaseModel):
    hopital_id: str = Field(..., examples=["H01"])
    nom: str = Field(..., examples=["HPM / HUPM"])
    adresse: Optional[str] = None
    quartier: Optional[str] = None
    lat: float = Field(..., description="Latitude (pour calculer le trajet avec OSRM).", examples=[31.58981])
    lon: float = Field(..., description="Longitude.", examples=[-8.00184])
    telephone: Optional[str] = Field(None, description="Numéro des urgences si le besoin est une urgence, sinon le standard.")
    position_approximative: bool = Field(..., description="Vrai si les coordonnées de la clinique sont approximatives.")


class ReponseFiltre(BaseModel):
    cliniques: List[Clinique]
    nombre: int
    message: Optional[str] = Field(None, description="Renseigné si aucune clinique ne convient.")


class Trajet(BaseModel):
    hopital_id: str = Field(..., examples=["H01"])
    trajet_min: float = Field(..., ge=0, description="Durée du trajet en minutes (OSRM).", examples=[14])


class DemandeTop3(Demande):
    trajets: List[Trajet] = Field(..., min_length=1, description="Trajet calculé par l'application pour chaque clinique renvoyée par /filtrer.")
    nombre: int = Field(3, ge=1, le=10, description="Nombre de cliniques à renvoyer.")


class Resultat(Clinique):
    rang: int = Field(..., examples=[1])
    attente_min: int = Field(..., description="Attente prédite par le modèle, en minutes.", examples=[30])
    trajet_min: int = Field(..., examples=[14])
    total_min: int = Field(..., description="trajet_min + attente_min.", examples=[44])
    raison: str = Field(..., description="Explication du classement, à afficher à l'utilisateur.")


class ReponseTop3(BaseModel):
    resultats: List[Resultat]
    heure_locale: str = Field(..., description="Heure locale utilisée pour la prédiction.")
    message: Optional[str] = None
    avertissement: str = AVERTISSEMENT


def _heure(d: Demande) -> datetime:
    q = d.quand
    if q is None:
        return datetime.now(ZoneInfo("Africa/Casablanca")).replace(tzinfo=None)
    return q.astimezone(ZoneInfo("Africa/Casablanca")).replace(tzinfo=None) if q.tzinfo else q


MSG_VIDE = "Aucune clinique ne correspond à ce besoin à cette heure. Pour une urgence vitale, appelez le 15 (SAMU)."


@app.post("/filtrer", response_model=ReponseFiltre, tags=["Recommandation"], summary="Cliniques admissibles (règles sans ML)",
          description="Garde les cliniques qui proposent la spécialité ; pour une urgence : urgences 24h, spécialité disponible aux urgences et, "
                      "au niveau 3, déchocage ou réanimation ; sinon : clinique ouverte (horaires, dimanche, jours fériés).")
def filtrer_cliniques(d: Demande):
    cands = filtrer(d.besoin.value, d.specialite.value, d.niveau_urgence, _heure(d))
    return ReponseFiltre(cliniques=cands, nombre=len(cands), message=None if cands else MSG_VIDE)


@app.post("/top3", response_model=ReponseTop3, tags=["Recommandation"], summary="Top 3 : attente prédite + trajet",
          description="Re-applique le filtrage, prédit l'attente de chaque clinique, ajoute le trajet fourni et classe par temps total. "
                      "Les cliniques sans trajet fourni sont écartées.")
def classer(d: DemandeTop3):
    quand = _heure(d)
    cands = filtrer(d.besoin.value, d.specialite.value, d.niveau_urgence, quand)
    trajets = {t.hopital_id: t.trajet_min for t in d.trajets}
    res = top3(cands, trajets, d.besoin.value, d.specialite.value, d.niveau_urgence, quand, d.nombre)
    return ReponseTop3(resultats=res, heure_locale=quand.isoformat(timespec="minutes"), message=None if res else MSG_VIDE)


@app.get("/specialites", response_model=List[str], tags=["Référentiels"], summary="Les 18 spécialités acceptées")
def specialites():
    return [s.value for s in Specialite]


@app.get("/sante", tags=["Supervision"], summary="Le service répond")
def sante():
    return {"etat": "ok"}