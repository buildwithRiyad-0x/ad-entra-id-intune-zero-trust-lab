# Version scriptée (bonus)

[← Retour à l'accueil](../README.md)

Le lab présenté sur la page d'accueil a été construit **à la main**, dans les portails, pour comprendre chaque étape.
Ce dossier contient en plus une version **automatisée** du même environnement, en PowerShell et Microsoft Graph.

> **État :** les scripts passent les contrôles hors ligne (analyse PSScriptAnalyzer, tests Pester, validation du modèle ARM) dans GitHub Actions.
> Ils n'ont **pas encore été exécutés de bout en bout** sur un tenant. Relis-les avant de les lancer sur un tenant réel.

## Ce que couvrent les scripts

| Pilier | Réalisation | Code |
|---|---|---|
| **Identité sur site** | Forêt AD DS (`.internal`), modèle d'administration en tiers (OU Tier 0/1/2, comptes admin séparés jamais synchronisés, `Protected Users`, FGPP), groupes AGDLP, délégation au soutien, corbeille AD, clé racine KDS | [`scripts/01-OnPrem`](scripts/01-OnPrem) |
| **Identité hybride** | Prérequis d'Entra Connect, correction des UPN, jonction hybride (SCP), licences par groupe sur un groupe AD synchronisé | [`04-Set-HybridIdentityPrereqs.ps1`](scripts/01-OnPrem/04-Set-HybridIdentityPrereqs.ps1), [`12-New-EntraGroups.ps1`](scripts/02-Entra/12-New-EntraGroups.ps1) |
| **Accès (Zero Trust)** | 9 politiques d'accès conditionnel en **JSON paramétré**, toujours déployées en report-only ; 2 comptes break-glass dans un groupe d'exclusion *role-assignable* ; passkeys / FIDO2 / TAP ; PIM sans accès permanent | [`config/conditional-access`](config/conditional-access), [`scripts/02-Entra`](scripts/02-Entra) |
| **Appareils** | Filtres d'assignation, conformité, anneaux de mise à jour, sécurité des points de terminaison, conformité personnalisée en PowerShell, export des GPO pour Group Policy analytics | [`scripts/03-Intune`](scripts/03-Intune) |
| **Surveillance et gouvernance** | Modèle **ARM** : Log Analytics (Canada, plafond 1 Go/jour), verrou, Azure Policy « Allowed locations », groupe d'actions, alertes (break-glass, modification des CA), budget, RBAC au moindre privilège ; 9 requêtes **KQL** | [`infra`](infra), [`30-Deploy-Monitoring.ps1`](scripts/04-Azure/30-Deploy-Monitoring.ps1) |
| **Assurance** | Évaluation Zero Trust (~30 contrôles en lecture seule, correspondance MITRE ATT&CK, rapport HTML avant / après) ; export de la configuration dans Git (dérive + restauration) ; tests Pester | [`40-Invoke-ZeroTrustAssessment.ps1`](scripts/05-Validation/40-Invoke-ZeroTrustAssessment.ps1), [`tests`](tests) |

## Choix d'ingénierie

- **Microsoft Graph uniquement** : chaque appel passe par `Invoke-MgGraphRequest` (seul `Microsoft.Graph.Authentication` est nécessaire). Les modules MSOnline et AzureAD ont été retirés en 2025.
- **Aucun identifiant de tenant dans Git** : les modèles CA utilisent des jetons (`{{EXCLUDE_GROUP}}`, `{{ADMIN_ROLES}}`…) résolus à l'exécution ; les rôles sont résolus par leur nom.
- **Sûr par défaut** : le code n'active jamais une politique CA ; le groupe d'exclusion est *role-assignable*, donc seuls des admins privilégiés peuvent en changer les membres.
- **Compromission d'AD ≠ compromission du tenant** : les rôles Entra privilégiés vont seulement à des comptes infonuagiques, et l'évaluation échoue si un compte synchronisé en détient un.
- **Conformité adaptée aux VM** : les contrôles *Device Health Attestation* sont optionnels, car ils ne sont pas fiables sur une machine virtuelle.

## Organisation

```
config/          lab.config.psd1 (source unique de configuration), users.csv, conditional-access/*.json
src/ZTLab/       module commun : configuration, journalisation, appels Graph, rôles et licences
scripts/         00-Host, 01-OnPrem, 02-Entra, 03-Intune, 04-Azure, 05-Validation
infra/           azuredeploy.json (ARM), paramètres, kql/*.kql
tests/           Pester : Repository (hors ligne, CI) + Tenant (tenant réel)
evidence/        rapports générés sur les postes clients
reports/         rapports de l'évaluation Zero Trust (non versionnés)
```

## Démarrage rapide

Toutes les commandes s'exécutent depuis ce dossier (`automation/`). Le guide complet, avec les réglages de portail et le dépannage : **[GUIDE-AUTOMATISE.md](GUIDE-AUTOMATISE.md)**.

```powershell
# Poste d'administration (PowerShell 7)
.\scripts\00-Host\Install-LabPrerequisites.ps1
# modifier config\lab.config.psd1 (TenantDomain / UpnSuffix)

# DC01 (Windows PowerShell 5.1, administrateur)
.\scripts\01-OnPrem\01-Initialize-DC.ps1           # deux fois (renommage, puis forêt)
.\scripts\01-OnPrem\02-New-ADTieredStructure.ps1
.\scripts\01-OnPrem\03-Set-ADSecurityBaseline.ps1
.\scripts\01-OnPrem\04-Set-HybridIdentityPrereqs.ps1   # puis installer Entra Connect Sync (voir le guide)

# Nuage (PowerShell 7)
Import-Module .\src\ZTLab\ZTLab.psd1; Connect-ZTLab
.\scripts\04-Azure\30-Deploy-Monitoring.ps1 -AlertEmail <courriel>
.\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label before
.\scripts\02-Entra\11-New-EmergencyAccess.ps1
.\scripts\02-Entra\12-New-EntraGroups.ps1
.\scripts\02-Entra\13-Set-AuthenticationMethods.ps1
.\scripts\02-Entra\14-New-ConditionalAccess.ps1 -DisableSecurityDefaults
.\scripts\02-Entra\15-New-PimAssignments.ps1
.\scripts\03-Intune\20-New-IntuneFoundation.ps1
.\scripts\05-Validation\40-Invoke-ZeroTrustAssessment.ps1 -Label after
.\scripts\03-Intune\21-Export-ZTLabConfig.ps1
```
