---
name: new-api
description: "Créer une nouvelle API métier ou un nouvel api-proxy avec sa structure complète et son infrastructure Azure : dépôt GitHub, squelette Maven (archetype), pipelines Azure DevOps, ruleset, modules Terraform prod et test dans azure-infrastructure (App Service, identité managée, app registration et scope OAuth2, Key Vault, WAF Fortiweb), configuration Spring, README, port local. Mots-clés : nouvelle API, nouveau proxy, api-proxy, créer une API, scaffold, archetype, Terraform, azure-infrastructure, Fortiweb, WAF, pipeline."
---

# Création d'une API

Ce skill crée la structure et l'infrastructure, rien de métier. Ensuite :

| Besoin | Skill |
|---|---|
| Base PostgreSQL | `new-postgresql-database` |
| Premiers endpoints, permissions, configuration, secrets | `update-api` |
| SPA cliente | `new-spa` (ou `new-api-spa` pour créer les deux en un run) |

Le script `scripts/New-ApiSpaRepositories.ps1` du dépôt `.github` fait le travail : dépôt GitHub (README, topics, équipe), squelette sur la branche `yyyyMMdd-init` (archetype Maven), pipelines ADO, ruleset `require-ci-status-check`, PR d'init, modules Terraform prod et test sur la branche `yyyyMMdd-<nom>` d'`azure-infrastructure` et PR infra. Le module Terraform porte déjà `key_vault = var.key_vault`.

## Entrées à demander

Ne jamais deviner une entrée : poser les questions manquantes en une fois.

| Entrée | Paramètre | Remarque |
|---|---|---|
| Nom | `-Name` | minuscules, chiffres, tirets ; dépôt `api-<nom>`, package `fr.nutriset.api<nom sans tiret>`. Un proxy se nomme `proxy-<x>` |
| Exposition Fortiweb | `-WafPreset` | `PartoutSaufOT` (internet compris), `InterneSaufOT`, `OTUniquement` |
| API consommée par d'autres API Java | `-DefinitionPipeline $true\|$false` | crée le pipeline de publication du jar de définition |
| CORS App Service | `-EnableCors` | demander s'il est nécessaire |
| Port local | `-LocalPort` | défaut : plus grand port des `.run` existants + 1 ; le proposer, l'utilisateur valide ; port de debug = port - 2000 |
| Base de données, secrets, domaine métier | aucun | pour enchaîner les bons skills après la création |

## Procédure

1. Prérequis : `gh auth login` avec SSO sur l'organisation (retirer `GH_TOKEN` de la session s'il est défini), accès Azure DevOps, clone d'`azure-infrastructure` à jour (`git fetch`) et à arbre propre (le script change de branche).
2. Essai à blanc, résultat montré à l'utilisateur :

   ```powershell
   .\scripts\New-ApiSpaRepositories.ps1 -Name <nom> -Only Api -WafPreset <preset> -DefinitionPipeline <$true|$false> -DryRun
   ```

3. Confirmation, puis le même appel sans `-DryRun`. `-NoPublish` committe la partie infra en local sans push, PR ni création GitHub.
4. Afficher les URLs des PR du résumé final.

## Compléter le squelette

Sur une branche `yyyyMMdd-<sujet>` du dépôt de l'API, en prenant une API récente du même type comme référence (`api-extranet` pour une API métier, un `api-proxy-*` récent pour un proxy) :

- Routes : tout endpoint commence en `/api/v1/...` ; corriger le squelette s'il ne le fait pas et le signaler.
- Configuration (`configuration/spring-config/spring/static/api-<nom>/application-{dev,test,prod}.yml`) : uniquement les clés que le squelette exige au démarrage, dans les trois fichiers. Les permissions arrivent avec les premiers endpoints (`update-api`). Ne jamais toucher `generated/`.
- Aucune configuration dans `src/main/resources`.
- `.run/` : port et port de debug validés.
- README structuré : description, endpoint → permission, proxies appelés, clés de configuration, tables Flyway, lancement en local.
- Domaine : rattacher l'API au contrat `domains/<nom>/<nom>.md` et au `workspaces/<nom>.code-workspace` du dépôt `.github` (créés depuis le gabarit du skill `spa-api-end-to-end` s'ils n'existent pas), et vérifier le topic `domain-<nom>` du dépôt.

## Après l'apply Terraform

- `configuration/spring-config/spring/generated/api-<nom>/application-{test,prod}.yml` est généré (`azure.client.id`, `azure.client.name`...) : faire un `git pull` du dépôt `configuration`.
- App roles de l'API : à ajouter dans le module Terraform (`oauth2.app_roles`, prod et test), sur le modèle de `controle-gestion.modules.tf`, avant de déclarer les permissions.
- Vérifier que les pipelines ADO utilisent `main` et que le ruleset est actif.

## Compte rendu

1. Dépôt, branches et PR créés.
2. Actions manuelles : merge des PR (init, infra), apply Terraform, app roles, topics de domaine, publication du jar de définition le cas échéant.
3. Skills à enchaîner (`new-postgresql-database`, `update-api`, `new-spa`).
4. Ce qui n'a pas pu être vérifié (pipelines, apply).
5. Aucun commit fait par Copilot en dehors du script lancé par l'utilisateur.
