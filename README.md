# Lab Zero Trust : Active Directory · Microsoft Entra ID · Intune

🇬🇧 [English version](README.en.md)

**Statut :** 🚧 en cours — étapes 1 à 4 terminées sur 8 (voir [Avancement](#avancement)).

---

## En 30 secondes

J'ai construit **seul et entièrement à la main** une version miniature de l'informatique d'une entreprise :
un serveur qui gère les comptes des employés dans les bureaux (**Active Directory**), relié au nuage de Microsoft (**Microsoft Entra ID**).

Je l'ai ensuite sécurisé selon l'approche **Zero Trust** (« ne jamais faire confiance, toujours vérifier ») :
personne n'est digne de confiance par défaut, et chaque connexion est vérifiée : **qui** se connecte, **depuis quel appareil**, **d'où**, et avec **quel niveau de risque**.

**Les problèmes réels que ce lab règle :**

| Risque pour une entreprise | Ce que j'ai mis en place |
|---|---|
| Un mot de passe volé suffit pour entrer | Authentification multifacteur (MFA) et règles d'accès conditionnel |
| Hameçonnage des administrateurs | Clés d'accès (passkeys) résistantes à l'hameçonnage ; SMS désactivé |
| Comptes administrateurs trop puissants en permanence | Droits d'administration **temporaires**, demandés et approuvés (PIM) |
| Une attaque ne se voit pas | Journaux centralisés et **alerte automatique**, testée |
| Une mauvaise règle bloque tout le monde | Comptes d'urgence et règles testées en **mode simulation** avant activation |

**Mots-clés :** Active Directory · GPO · DNS · Microsoft Entra ID · Entra Connect · Accès conditionnel · MFA · PIM · Identity Protection ·
Azure (Log Analytics, KQL, Azure Policy) · Microsoft Intune *(en cours)* · PowerShell · VMware

---

## Avancement

| Étape | Contenu | État |
|---|---|---|
| 1 | **Active Directory** sur site : comptes, groupes, unités d'organisation, stratégies de groupe | ✅ Terminé |
| 2 | **Surveillance Azure** : centralisation des journaux, règles de gouvernance, budget | ✅ Terminé |
| 3 | **Identité hybride** : synchronisation d'Active Directory vers le nuage (Entra Connect) | ✅ Terminé |
| 4 | **Zero Trust** : MFA, accès conditionnel, droits admin temporaires (PIM), alertes | ✅ Terminé |
| 5 | **Intune** : gestion et conformité des postes de travail | 🚧 En cours |
| 6 | Poste **Windows 11** relié à la fois au domaine et au nuage (jonction hybride) | ⏳ À venir |
| 7 | *(Bonus)* Poste Windows 11 100 % infonuagique | ⏳ À venir |
| 8 | Activation des règles, démonstration et preuves finales | ⏳ À venir |

---

## Comment c'est construit

```mermaid
flowchart LR
  subgraph SITE["Sur site (VMware)"]
    DC01["DC01 - Windows Server 2022<br/>Active Directory, DNS, GPO<br/>Entra Connect"]
    CL01["CL01 - Windows 11<br/>(à venir)"]:::avenir
  end
  subgraph CLOUD["Nuage Microsoft"]
    ENTRA["Microsoft Entra ID<br/>MFA, accès conditionnel, PIM"]
    INTUNE["Microsoft Intune<br/>(en cours)"]:::avenir
    LAW["Azure Log Analytics<br/>journaux, KQL, alertes"]
  end
  DC01 -->|synchronise comptes et groupes| ENTRA
  ENTRA -->|journaux de connexion et d'audit| LAW
  CL01 -.->|jonction hybride| ENTRA
  CL01 -.->|inscription| INTUNE
  INTUNE -.->|état de conformité| ENTRA
  classDef avenir stroke-dasharray: 5 5
```

*Traits pleins : en place. Pointillés : à venir.*

### Ce que j'ai réalisé

| Domaine | Réalisé | Pourquoi c'est important |
|---|---|---|
| **Active Directory** | Forêt `corp.zerotrust.internal`, unités d'organisation par service, **modèle d'administration par niveaux** (Tier 0/1/2), groupes selon la méthode AGDLP, délégation de la réinitialisation des mots de passe au soutien technique, politique de mots de passe renforcée pour les admins (FGPP), groupe *Protected Users*, corbeille AD, stratégies de groupe (inscription automatique à Intune, LLMNR désactivé, journalisation PowerShell) | La majorité des entreprises fonctionnent encore avec Active Directory. Le modèle par niveaux limite les dégâts si un compte est volé. |
| **Identité hybride** | Entra Connect Sync avec synchronisation du hachage des mots de passe et réécriture vers AD, **filtrage par unité d'organisation** (les comptes qui contrôlent AD ne sont jamais envoyés dans le nuage), suffixe de connexion (UPN) routable | Un seul identifiant pour l'employé, partout. Si le nuage est compromis, l'attaquant ne peut pas remonter vers le domaine. |
| **Zero Trust** | 2 comptes d'urgence (*break-glass*) exclus des règles, **exclusion prouvée** avec l'outil *What If* ; méthodes Authenticator, passkeys FIDO2 et passe d'accès temporaire, SMS désactivé ; **9 règles d'accès conditionnel** en mode simulation ; **PIM** : rôle *Global Administrator* limité à 2 h, avec MFA, justification et approbation ; Identity Protection | On protège l'accès à chaque connexion, et aucun administrateur ne garde de droits permanents. |
| **Surveillance et gouvernance** | Espace Log Analytics, journaux Entra ID envoyés automatiquement, requêtes **KQL**, **alerte à chaque tentative de connexion d'un compte d'urgence** (testée et déclenchée), Azure Policy (ressources au Canada seulement), verrou anti-suppression, budget | On ne se contente pas de bloquer : on **détecte** et on **prouve**. |

### Décisions clés

- **Tester avant d'activer.** Les 9 règles d'accès conditionnel ont d'abord été déployées en *report-only* : elles sont évaluées et journalisées, sans bloquer personne.
- **Ce qu'on retire en protection, on le compense en détection.** Les comptes d'urgence échappent aux règles, donc chaque tentative de connexion déclenche une alerte.
- **Les comptes qui contrôlent Active Directory ne vont jamais dans le nuage.** Le filtrage par unité d'organisation les garde sur site.
- **Zéro administrateur permanent.** Les rôles sensibles sont *éligibles* : on les active au besoin, pour une durée limitée.

Toutes les justifications : [docs/02-choix-techniques.md](docs/02-choix-techniques.md)

---

## Preuves

Les captures d'écran sont ajoutées au fil des étapes, dans [docs/captures](docs/captures/README.md).

---

## Pour aller plus loin

| Document | Pour qui | Contenu |
|---|---|---|
| [Guide étape par étape](docs/01-guide-etape-par-etape.md) | Technicien | Chaque étape du lab : où cliquer, quoi saisir, pourquoi, comment vérifier |
| [Choix techniques](docs/02-choix-techniques.md) | Gestionnaire, technicien | Chaque décision : contexte, choix, raison, alternative écartée |
| [Certifications MD-102 et AZ-104](docs/03-certifications-md102-az104.md) | Recruteur technique | Correspondance entre le lab et les compétences des certifications Microsoft *(en anglais)* |
| [Version scriptée](automation/README.md) | Technicien | Bonus : le même lab automatisé en PowerShell et Microsoft Graph |

## Organisation du dépôt

```
README.md             ← vous êtes ici
docs/                 ← guide, choix techniques, certifications, captures
automation/           ← version scriptée (PowerShell, modèles Azure, requêtes KQL, tests)
```

---

## À propos

**Riyad Trii** — Administrateur des identités et des postes de travail Microsoft : Entra ID, Intune, Active Directory, Azure, PowerShell.
Expérience en environnement hybride dans le secteur public.

<!-- LinkedIn : ajouter le lien du profil ici -->

> Environnement de laboratoire avec des utilisateurs fictifs. Aucune donnée réelle d'employeur ni de client. Non affilié à Microsoft.
