import '../models/site.dart';

final List<Site> sitesParDefaut = [
  // 1. COTES EN TEMPS RÉEL
  const Site(
    nom: 'Geny',
    adresse: 'https://geny.com',
    categorie: Categorie.cotes,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Genybet',
    adresse: 'https://m.genybet.fr/',
    categorie: Categorie.cotes,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Boturfers Cotes',
    adresse: 'https://boturfers.fr',
    categorie: Categorie.cotes,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Le Paddock',
    adresse: 'https://www.le-paddock.fr/',
    categorie: Categorie.cotes,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Turf.bzh',
    adresse: 'https://turf.bzh',
    categorie: Categorie.cotes,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'ZEturf',
    adresse: 'https://zeturf.fr',
    categorie: Categorie.cotes,
    etat: EtatSite.inaccessible,
  ),

  // 2. SYNTHÈSE DE LA PRESSE
  const Site(
    nom: 'Le Boss du Turf',
    adresse: 'https://www.lebossduturf.com/?m=1',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Turf-Pronostics',
    adresse: 'https://www.turf-pronostics.com/pronostics-quinte-du-jour-pmu/',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Boturfers Presse',
    adresse: 'https://boturfers.fr',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Statoprono',
    adresse: 'http://www.statoprono.com/',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Prono-Turf-Gratuit',
    adresse: 'https://prono-turf-gratuit.fr',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'iTurf',
    adresse: 'https://www.iturf.fr/quinte/quinte-du-jour.php',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: "Elite Turf Côte d'Ivoire",
    adresse: 'https://onlc.fr',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Fréquence Turf',
    adresse: 'https://frequence-turf.fr/pronostics-quinte/',
    categorie: Categorie.presse,
    etat: EtatSite.inaccessible,
  ),

  // 3. MUSIQUE ET STATISTIQUES
  const Site(
    nom: 'Equidia',
    adresse: 'https://www.equidia.fr/pronostics',
    categorie: Categorie.musique,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Turf.fr',
    adresse: 'https://www.turf-fr.com/quinte/',
    categorie: Categorie.musique,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Paris-Turf',
    adresse: 'https://www.paris-turf.com/quinte/aujourdhui',
    categorie: Categorie.musique,
    etat: EtatSite.inaccessible,
  ),

  // 4. STATS JOCKEYS / ENTRAÎNEURS & ARRIVÉES EN DIRECT
  const Site(
    nom: 'Turfomania',
    adresse: 'https://turfomania.fr',
    categorie: Categorie.jockeys,
    etat: EtatSite.inaccessible,
  ),
  const Site(
    nom: 'Turfoo',
    adresse: 'https://www.turfoo.fr/pronostics-pmu/tierce/',
    categorie: Categorie.jockeys,
    etat: EtatSite.inaccessible,
  ),
];

List<Site> sitesDe(Categorie categorie) {
  return sitesParDefaut.where((s) => s.categorie == categorie).toList();
}
