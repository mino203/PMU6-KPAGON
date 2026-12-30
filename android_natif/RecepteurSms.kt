package __PAQUET__

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Telephony
import android.telephony.SmsManager
import org.json.JSONArray
import org.json.JSONObject

// Reçoit les SMS et répond seul, même si l'application est fermée.
// Les données sont écrites par Flutter (lib/services/config_sms.dart) dans les préférences partagées.
class RecepteurSms : BroadcastReceiver() {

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

        for (message in Telephony.Sms.Intents.getMessagesFromIntent(intent)) {
            val expediteur = message.originatingAddress ?: continue
            val corps = message.messageBody?.trim() ?: continue

            // Numéro non enregistré : aucune réponse
            if (!estEnregistre(numeros, expediteur)) continue
            // Texte différent du code : aucune réponse
            if (code.isEmpty() || corps != code) continue

            val reponse = if (System.currentTimeMillis() > finMs) {
                "Code expiré"
            } else {
                construireLignes(lignesBrut)
            }
            envoyer(context, expediteur, reponse)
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

    // Lignes disponibles, dans l'ordre : dernière minute, 45 mn, H1. Une ligne vide est omise.
    private fun construireLignes(brut: String): String {
        val lignes = try {
            JSONObject(brut)
        } catch (e: Exception) {
            JSONObject()
        }
        val libelles = listOf(
            "DM" to "Dernière minute",
            "45" to "45 mn",
            "H1" to "H1"
        )
        val morceaux = mutableListOf<String>()
        for ((cle, libelle) in libelles) {
            val tableau = lignes.optJSONArray(cle) ?: continue
            if (tableau.length() == 0) continue
            val nums = (0 until tableau.length()).map { tableau.optInt(it).toString() }
            morceaux.add("$libelle : ${nums.joinToString("-")}")
        }
        return if (morceaux.isEmpty()) "Réessayer plus tard" else morceaux.joinToString("\n")
    }

    @Suppress("DEPRECATION")
    private fun envoyer(context: Context, destinataire: String, texte: String) {
        try {
            val gestionnaire = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                context.getSystemService(SmsManager::class.java)
            } else {
                SmsManager.getDefault()
            }
            gestionnaire.sendTextMessage(destinataire, null, texte, null, null)
        } catch (e: Exception) {
            // Échec d'envoi (permission refusée, réseau) : pas de nouvelle tentative
        }
    }
}
