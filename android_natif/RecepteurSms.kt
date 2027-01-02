package __PAQUET__

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Telephony
import android.telephony.SmsManager
import org.json.JSONArray
import org.json.JSONObject
import java.util.Calendar
import java.util.Locale

// Reçoit les SMS et répond seul, même si l'application est fermée.
// Les données sont écrites par Flutter (lib/services/config_sms.dart) dans les préférences partagées.
class RecepteurSms : BroadcastReceiver() {

    // Marge ajoutée au délai affiché « réessayer dans… » (en minutes). 0 = temps exact.
    private val MARGE_MINUTES = 0L

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return

        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val configBrut = prefs.getString("flutter.sms_config_v1", null) ?: return
        val lignesBrut = prefs.getString("flutter.sms_lignes_v1", null) ?: "{}"

        val config = try {
            JSONObject(configBrut)
        } catch (e: Exception) {
            return
        }
        val numeros = config.optJSONArray("numeros") ?: JSONArray()
        val code = config.optString("code", "")
        val finMs = config.optLong("fin_ms", 0L)

        // Carte SIM qui a reçu le SMS : la réponse partira de cette même carte
        val idCarte = intent.getIntExtra("subscription", -1)

        for (message in Telephony.Sms.Intents.getMessagesFromIntent(intent)) {
            val expediteur = message.originatingAddress ?: continue
            val corps = message.messageBody?.trim() ?: continue

            // Numéro non enregistré : aucune réponse
            if (!estEnregistre(numeros, expediteur)) continue
            // Texte différent du code : aucune réponse
            // Sans distinction de majuscules et minuscules
            if (code.isEmpty() ||
                corps.uppercase(Locale.ROOT) != code.uppercase(Locale.ROOT)
            ) continue

            val reponse = if (System.currentTimeMillis() > finMs) {
                "Code expiré"
            } else {
                construireLignes(lignesBrut)
            }
            envoyer(context, idCarte, expediteur, reponse)
        }
    }

    // Compare les chiffres du numéro (sans espaces ni +), sur les 8 derniers chiffres
    private fun estEnregistre(numeros: JSONArray, expediteur: String): Boolean {
        val chiffresExp = expediteur.filter { it.isDigit() }
        for (i in 0 until numeros.length()) {
            val chiffres = numeros.optString(i, "").filter { it.isDigit() }
            if (chiffres.isEmpty()) continue
            if (chiffres == chiffresExp) return true
            if (chiffres.length >= 8 && chiffresExp.length >= 8 &&
                chiffres.takeLast(8) == chiffresExp.takeLast(8)
            ) {
                return true
            }
        }
        return false
    }

    // Lignes dans l'ordre : dernière minute, 45 minutes, une heure (H1).
    // Une ligne sans proposition affiche un point d'interrogation par numéro.
    // Si la synthèse n'est pas prête, le SMS indique le délai avant le prochain moment de calcul.
    private fun construireLignes(brut: String): String {
        val lignes = try {
            JSONObject(brut)
        } catch (e: Exception) {
            JSONObject()
        }
        // Toutes les courses du jour sont terminées
        if ((lignes.optJSONArray("FIN")?.length() ?: 0) > 0) {
            return "Plus de course aujourd'hui. Prochain pronostic demain."
        }

        // Minute actuelle et prochain moment de calcul (minutes depuis 1970, UTC)
        val maintenantMin = System.currentTimeMillis() / 60000L
        var prochainMin: Long? = null
        val moments = lignes.optJSONArray("MOMENTS")
        if (moments != null) {
            for (i in 0 until moments.length()) {
                val m = moments.optLong(i)
                if (m > maintenantMin && (prochainMin == null || m < prochainMin)) prochainMin = m
            }
        }
        val prochain = prochainMin

        val libelles = listOf(
            "DM" to "Dernière minute",
            "45" to "45 minutes",
            "H1" to "Une heure"
        )
        val morceaux = mutableListOf<String>()
        var aDesNumeros = false
        for ((cle, libelle) in libelles) {
            val tableau = lignes.optJSONArray(cle)
            val nums = if (tableau == null || tableau.length() == 0) {
                List(6) { "?" }
            } else {
                aDesNumeros = true
                (0 until tableau.length()).map { tableau.optInt(it).toString() }
            }
            morceaux.add("$libelle : ${nums.joinToString(" - ")}")
        }

        if (aDesNumeros) {
            if (prochain != null) {
                morceaux.add("Prochain pronostic à ${heure(prochain)}")
            }
            return morceaux.joinToString("\n")
        }
        // Aucune course lue aujourd'hui : rien à annoncer
        if (moments == null || moments.length() == 0) {
            return "Pas de pronostic pour le moment. Pas encore de course lue aujourd'hui, réessayer plus tard."
        }
        if (prochain == null) {
            return "Pas de pronostic pour le moment. Plus de pronostic à venir aujourd'hui."
        }
        val attente = prochain - maintenantMin + MARGE_MINUTES
        return "Pas de pronostic pour le moment. Réessayer dans ${duree(attente)}."
    }

    // Heure locale d'un moment (minutes depuis 1970), au format 14h30
    private fun heure(minutes: Long): String {
        val calendrier = Calendar.getInstance()
        calendrier.timeInMillis = minutes * 60000L
        return String.format(
            Locale.ROOT,
            "%02dh%02d",
            calendrier.get(Calendar.HOUR_OF_DAY),
            calendrier.get(Calendar.MINUTE)
        )
    }

    // Durée lisible : « 45 minutes », « 2 h » ou « 2 h 15 »
    private fun duree(minutes: Long): String {
        if (minutes < 60) return "$minutes minutes"
        val heures = minutes / 60
        val reste = minutes % 60
        return if (reste == 0L) "$heures h" else "$heures h $reste"
    }

    // Envoie la réponse depuis la carte qui a reçu le SMS (idCarte). Si elle est inconnue,
    // on utilise la carte par défaut pour les SMS.
    @Suppress("DEPRECATION")
    private fun envoyer(context: Context, idCarte: Int, destinataire: String, texte: String) {
        try {
            val gestionnaire: SmsManager = if (idCarte >= 0) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    context.getSystemService(SmsManager::class.java).createForSubscriptionId(idCarte)
                } else {
                    SmsManager.getSmsManagerForSubscriptionId(idCarte)
                }
            } else {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    context.getSystemService(SmsManager::class.java)
                } else {
                    SmsManager.getDefault()
                }
            }
            gestionnaire.sendTextMessage(destinataire, null, texte, null, null)
        } catch (e: Exception) {
            // Échec d'envoi (permission refusée, réseau) : pas de nouvelle tentative
        }
    }
}
