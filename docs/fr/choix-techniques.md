# Choix techniques — pourquoi chaque décision

[← Retour à l'accueil](../../README.fr.md) · [English version (design decisions)](../design-decisions.md)

Chaque décision est formulée comme en revue d'architecture : **contexte → décision → raison → alternative écartée**.
C'est aussi la meilleure préparation aux questions d'entrevue.

---

### DD-01 — Entra Connect Sync plutôt que Cloud Sync
- **Décision** : Microsoft Entra Connect Sync 2.6.x, installé sur DC01.
- **Raison** : l'assistant configure le **SCP de la jonction hybride** et le **password writeback**, et c'est le scénario le plus répandu dans les grandes organisations et au gouvernement. Les nouvelles installations utilisent l'**authentification par application** (certificat) : il n'y a plus de compte de synchronisation « utilisateur » à protéger dans le cloud.
- **Alternative** : Cloud Sync (agent léger, multi-forêt déconnectée). Il prend maintenant en charge la synchronisation d'appareils pour la jonction hybride (agent ≥ 1.1.1107, SCP configuré par script). C'est un bon choix pour une fusion-acquisition.
- **Compromis assumé** : Connect sur un DC est supporté, mais le serveur devient **Tier 0** et doit être durci comme tel.

### DD-02 — Synchronisation du hachage des mots de passe (PHS)
- **Raison** : aucune dépendance sur site pour l'authentification (résilience si le DC tombe), et **détection des identifiants divulgués** par Identity Protection. C'est la recommandation Microsoft.
- **Alternatives** : PTA (dépendance à des agents sur site), AD FS (infrastructure lourde, cible d'attaques de type Golden SAML).

### DD-03 — Forêt non routable, suffixe UPN routable
- **Contexte** : beaucoup d'organisations ont une forêt `.local` historique.
- **Décision** : forêt `corp.zerotrust.internal` (TLD réservé par l'ICANN en 2024), utilisateurs synchronisés avec l'UPN `@<tenant>.onmicrosoft.com`.
- **Raison** : on reproduit le cas réel de migration. Le nom de la forêt n'a pas d'importance pour la jonction hybride, mais l'**UPN de l'utilisateur doit être routable** (sinon l'erreur MDM `0x8018002b` apparaît).

### DD-04 — Modèle d'administration en tiers, comptes admin jamais synchronisés
- **Décision** : OU `Admin` (Tier 0/1/2) **exclues** de la synchronisation ; comptes `t0-*` dans `Protected Users` et non délégables ; FGPP de 20 caractères minimum ; les rôles Entra privilégiés vont uniquement à des comptes **cloud-only** (`adm.cloudops`, break-glass).
- **Raison** : une **compromission d'AD ne doit pas devenir une compromission du tenant**, et inversement. Le contrôle ID-05 de l'évaluation échoue si un compte synchronisé détient un rôle privilégié.

### DD-05 — Deux trajectoires d'appareils
- **Parc existant** : jonction hybride + inscription automatique par **GPO** (*User Credential*). C'est la réalité de la majorité des organisations.
- **Nouveaux postes** : **Microsoft Entra join** via *Autopilot device preparation* (pas de hash matériel, groupe d'appareils rempli à l'inscription).
- **Raison** : on montre la cible (infonuagique) **et** le chemin de migration, sans réinstaller le parc.

### DD-06 — Accès conditionnel en code, report-only par défaut
- **Décision** : 9 politiques en JSON paramétré (`{{EXCLUDE_GROUP}}`, `{{ADMIN_ROLES}}`, `{{SYNC_ROLES}}`, `{{ALLOWED_LOCATION}}`) ; le script **force** `enabledForReportingButNotEnforced` ; l'application se fait à la main, dans l'ordre, après analyse de l'impact (journaux de connexion, KQL, What If).
- **Raison** : versionnement, revue par les pairs, reproductibilité multi-tenant, et **aucun identifiant de tenant dans Git**.
- **Convention de nommage** : `CA###-Portée-Apps-Plateforme-Contrôle`.
- **Break-glass** : 2 comptes cloud-only, Global Admin permanent, passkey/FIDO2, exclus via un groupe **role-assignable** (seuls les admins privilégiés peuvent en modifier les membres), alerte sur toute connexion.

### DD-07 — Filtres d'assignation plutôt que groupes dynamiques pour la configuration
- **Décision** : profils assignés à *All devices* + filtre `FLT-Windows11-Corporate` (`operatingSystemVersion` ≥ 10.0.22000.0 et propriété *Corporate*). Les groupes dynamiques servent au reporting et au ciblage d'identité.
- **Raison** : le filtre est évalué à l'enregistrement de l'appareil, sans délai de calcul d'appartenance. La propriété `osVersion` est dépréciée au profit de `operatingSystemVersion`.

### DD-08 — Conformité adaptée aux VM
- **Décision** : chiffrement vérifié par `storageRequireEncryption` ; les contrôles d'attestation d'intégrité (BitLocker, Secure Boot, Code integrity) sont **optionnels** (`-IncludeHealthAttestation`).
- **Raison** : l'attestation d'intégrité est mesurée au démarrage et n'est pas fiable en machine virtuelle. En production sur du matériel physique, on les active avec une période de grâce.
- **Extension** : conformité personnalisée en PowerShell pour les contrôles qu'Intune ne couvre pas (LLMNR, journalisation PowerShell, sauvegarde LAPS, XTS-AES 256, SMBv1).

### DD-09 — Windows LAPS en deux variantes
- **Postes** : sauvegarde dans **Microsoft Entra ID** via Intune (récupération dans le portail, rotation à distance, gestion automatique d'un compte personnalisé sur 24H2).
- **Serveurs** : sauvegarde **chiffrée dans AD DS** par GPO (`ADPasswordEncryptionEnabled`, niveau fonctionnel 2016).
- **Raison** : chaque population est gérée par son plan de contrôle. On bloque le mouvement latéral par réutilisation du mot de passe admin local (T1550.002).

### DD-10 — Cohabitation GPO / Intune
- **Décision** : les mêmes paramètres de durcissement existent en GPO (postes hybrides) et en settings catalog (postes infonuagiques) ; `MDMWinsOverGP` arbitre ; *Group Policy analytics* mesure ce qui est migrable.
- **Raison** : on migre progressivement sans double gestion conflictuelle.

### DD-11 — Règles ASR prêtes pour la co-gestion
- **Décision** : les 3 règles *standard protection* (pilotes signés vulnérables, vol d'identifiants LSASS, persistance WMI) et les règles Office/scripts sont en **Block**. *PSExec and WMI process creation* reste en **Audit**.
- **Raison** : cette règle casse le client ConfigMgr, qui repose sur WMI. C'est indispensable pour le prochain lab de co-gestion.

### DD-12 — Surveillance au Canada, gouvernée par le code
- **Décision** : template **ARM JSON** (format du parcours AZ-104) : Log Analytics en Canada Central, **Azure Policy « Allowed locations »** (résidence des données), verrou CanNotDelete, plafond d'ingestion de 1 Go/jour, budget, alertes (connexion break-glass, modification de CA), rôle *Log Analytics Reader* pour le groupe SOC.
- **Raison** : sécurité, coûts et conformité vérifiables. Les journaux de sécurité ne peuvent pas être supprimés par erreur.

### DD-13 — Microsoft Graph uniquement via `Invoke-MgGraphRequest`
- **Raison** : les modules MSOnline et AzureAD ont été retirés en 2025. Une seule dépendance (`Microsoft.Graph.Authentication`), un contrôle explicite de la version d'API (v1.0 vs beta) et des scripts compatibles PowerShell 5.1 et 7.

### DD-14 — Mesurer avant / après
- **Décision** : évaluation Zero Trust en lecture seule (~30 contrôles, MITRE ATT&CK) lancée au début et à la fin ; export de la configuration en JSON pour détecter la dérive (`git diff`).
- **Raison** : on démontre un **résultat mesurable**, pas seulement une liste de fonctionnalités activées.
