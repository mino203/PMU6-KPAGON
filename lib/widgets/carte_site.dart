import 'package:flutter/material.dart';
import '../models/affichage_site.dart';
import '../models/site.dart';
import '../services/points_sites.dart';
import '../theme/app_theme.dart';

class CarteSite extends StatelessWidget {
  final Site site;
  final int points;
  final int reponses;
  final int couches;
  final VoidCallback onAppuiLong;
  final AffichageSite? affichage;

  const CarteSite({
    super.key,
    required this.site,
    required this.onAppuiLong,
    this.points = 0,
    this.reponses = 0,
    this.couches = 0,
    this.affichage,
  });

  Widget _resultat(AffichageSite a) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final String ligne in a.lignes)
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              ligne,
              maxLines: 1,
              style: const TextStyle(
                color: AppColors.texte,
                fontWeight: FontWeight.bold,
                fontSize: 18,
                height: 1.25,
              ),
            ),
          ),
        if (a.heure != null)
          Text(
            a.heure!,
            style: const TextStyle(
              color: AppColors.texteSecondaire,
              fontSize: 11,
            ),
          ),
      ],
    );
  }

  // Nouveau tiercé : 18 cases carrées en 3 colonnes de 6, lues de haut en bas
  Widget _grilleCases() {
    final List<int> cases = PointsSites.instance.casesDe(site.nom);
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.bordure, width: 1),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (int r = 0; r < 6; r++)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (int c = 0; c < 3; c++) _caseTierce(c * 6 + r, cases),
              ],
            ),
        ],
      ),
    );
  }

  // Une case carrée de 16 × 16 : le nombre de points de la course, vide si la course n'est pas encore jouée
  Widget _caseTierce(int index, List<int> cases) {
    final int nombreCourses = PointsSites.instance.nombreCourses;
    // Trait si pas de pronostic ou course non reçue ; sinon 0, 1, 2 ou 3 points
    final String texte = index < cases.length
        ? (cases[index] < 0 ? '—' : '${cases[index]}')
        : (index < nombreCourses ? '—' : '');
    return Container(
      width: 16,
      height: 16,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: AppColors.bordure, width: 0.5),
      ),
      child: Text(
        texte,
        maxLines: 1,
        style: const TextStyle(
          color: AppColors.texte,
          fontWeight: FontWeight.bold,
          fontSize: 12,
          height: 1.0,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool etoile = PointsSites.instance.selectionFaite &&
        PointsSites.instance.estRetenu(site.nom);

    return GestureDetector(
      onLongPress: onAppuiLong,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.carte,
          border: Border.all(color: AppColors.bordure, width: 0.5),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          children: [
            _grilleCases(),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (etoile)
                        const Text(
                          '★ ',
                          style: TextStyle(
                            color: Color(0xFFFFC107),
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      Flexible(
                        child: Text(
                          site.nom,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppColors.texte,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Divider(color: AppColors.bordure, height: 12),
                  Text(
                    site.adresse.isEmpty ? 'Adresse non renseignée' : site.adresse,
                    style: const TextStyle(
                      color: AppColors.texteSecondaire,
                      fontSize: 13,
                    ),
                  ),
                  const Divider(color: AppColors.bordure, height: 12),
                  if (affichage == null)
                    const Text(
                      'Pronostic du site',
                      style: TextStyle(
                        color: AppColors.texteSecondaire,
                        fontSize: 13,
                      ),
                    )
                  else
                    _resultat(affichage!),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Points cumulés : en haut à droite
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: site.etat.couleur,
                  ),
                  child: Text(
                    '$points',
                    style: const TextStyle(
                      color: AppColors.texte,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                // Connexion : en dessous, inchangé
                Container(
                  width: 40,
                  height: 40,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: reponses > 0
                        ? const Color(0xFF43A047)
                        : couches > 0
                            ? const Color(0xFF757575)
                            : const Color(0xFF333333),
                  ),
                  child: Text(
                    '$reponses',
                    style: const TextStyle(
                      color: AppColors.texte,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
