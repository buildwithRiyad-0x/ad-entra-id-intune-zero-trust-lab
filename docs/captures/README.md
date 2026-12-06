# Captures d'écran

[← Retour à l'accueil](../../README.md)

Les preuves du lab, ajoutées au fil des étapes. Les noms de fichiers ci-dessous sont ceux à utiliser (en `.png`, dans ce dossier).

**Avant d'ajouter une capture :**
- recadre sur la partie utile, avec un zoom du navigateur à 100 % ;
- **floute** le nom du tenant, les adresses courriel, les adresses IP publiques et tout identifiant (tenant, abonnement) ;
- vérifie qu'aucun mot de passe, code ou jeton n'est visible.

⭐ = capture la plus parlante, à mettre en avant sur la page d'accueil et sur LinkedIn.

| # | Fichier | Ce qu'on doit voir | Étape | État |
|---|---|---|---|---|
| 01 | `01-ad-unites-organisation.png` | *Active Directory Users and Computers* : arborescence (Admin Tier 0/1/2, Staff, Groups, Workstations…) | 1 | à prendre |
| 02 | `02-gpo-liees.png` | *Group Policy Management* : GPO liées (inscription MDM, LLMNR, journalisation PowerShell) | 1 | à prendre |
| 03 | `03-azure-log-analytics.png` | Groupe de ressources `rg-zt-lab-monitoring` : espace `law-zt-lab`, verrou, politique, budget | 2 | à prendre |
| 04 | `04-entra-connect-sync.png` | *Synchronization Service Manager* : synchronisation réussie | 3 | à prendre |
| 05 | `05-utilisateurs-synchronises.png` | Entra ID → Users : *On-premises sync enabled = Yes* (aucun compte Tier 0) | 3 | à prendre |
| 06 | `06-methodes-authentification.png` | Méthodes d'authentification : Authenticator, Passkey (FIDO2), TAP activés ; SMS désactivé | 4 | à prendre |
| 07 | `07-acces-conditionnel-9-politiques.png` | Liste des politiques CA001 à CA009 en *Report-only* | 4 | à prendre |
| 08 ⭐ | `08-what-if-break-glass.png` | *What If* : compte d'urgence → **0 politique appliquée** (exclusion prouvée) | 4 | à prendre |
| 09 ⭐ | `09-pim-global-admin.png` | PIM → Global Administrator → *Role settings* : 2 h, MFA, justification, approbation | 4 | à prendre |
| 10 | `10-pim-adm-cloudops-eligible.png` | PIM → Assignments : `adm.cloudops` éligible à Intune Administrator et Security Administrator | 4 | à prendre |
| 11 ⭐ | `11-kql-connexions-break-glass.png` | Log Analytics : requête KQL avec les tentatives détectées (codes 50055, 50126) | 4 | à prendre |
| 12 | `12-alerte-break-glass.png` | Règle d'alerte `alert-breakglass-signin` déclenchée (ou courriel d'alerte) | 4 | à prendre |
| 13 | `13-intune-conformite.png` | Intune : politique de conformité `CP-Win11-Baseline` | 5 | à venir |
| 14 ⭐ | `14-cl01-jonction-hybride.png` | CL01 `dsregcmd /status` : AzureAdJoined YES, DomainJoined YES | 6 | à venir |
| 15 | `15-cl01-conforme.png` | Intune : CL01 *Compliant* | 6 | à venir |
| 16 ⭐ | `16-blocage-appareil-non-gere.png` | Navigateur d'un PC non géré : « You can't get there from here » | 8 | à venir |
| 17 | `17-journal-acces-conditionnel.png` | Entra → Sign-in logs → onglet *Conditional Access* d'une connexion | 8 | à venir |
