---
name: new-api-spa
description: "Créer une nouvelle application complète, paire de dépôts api-<nom> / spa-<nom>, en un seul run : dépôts GitHub, squelettes, pipelines Azure DevOps, ruleset, modules Terraform dans azure-infrastructure et pull requests, puis base, API et SPA par les skills dédiés. Pour une API seule utiliser new-api, pour une SPA seule new-spa. Mots-clés : nouvelle application, nouveau projet, paire API SPA, scaffold, création de dépôts."
---

# Création d'une paire api-<nom> / spa-<nom>

Orchestrateur : chaque partie a son skill, ce skill ne fait que les enchaîner.

| Étape | Skill |
|---|---|
| Dépôts, squelettes et Terraform des deux applications (un run du script, ci-dessous) | ici |
| Compléter le squelette de l'API | `new-api`, sections « Compléter le squelette » et « Après l'apply Terraform » |
| Base PostgreSQL | `new-postgresql-database` |
| Compléter le squelette de la SPA, second run `-LinkApi` | `new-spa` |
| Premières fonctionnalités | `spa-api-end-to-end`, `update-api`, `update-spa` |

Le script `scripts/New-ApiSpaRepositories.ps1` enchaîne : dépôts GitHub, squelette, pipelines ADO, ruleset, PR d'init, modules Terraform (prod et test) et PR infra.

## Procédure

1. Demander le nom (minuscules, chiffres, tirets, commence par une lettre). Ne jamais le deviner.
2. Confirmer que les deux sont à créer ; sinon basculer sur `new-api` ou `new-spa`.
3. Demander l'exposition Fortiweb si elle n'est pas donnée : `PartoutSaufOT`, `InterneSaufOT` ou `OTUniquement` (`-WafPreset`).
4. Demander si l'API est utilisée par d'autres API Java (`-DefinitionPipeline $true|$false`).
5. Lancer d'abord un essai à blanc et en montrer le résultat :

   ```powershell
   .\scripts\New-ApiSpaRepositories.ps1 -Name <nom> -WafPreset <preset> -DryRun
   ```

6. Demander confirmation, puis lancer sans `-DryRun`.
7. Afficher les URLs des PR du résumé final.

## Prérequis

- `gh auth login` avec SSO autorisé sur l'organisation (si `GH_TOKEN` est défini dans l'environnement, le retirer pour la session).
- Authentification Azure Artifacts pour npm, et accès Azure DevOps.
- Clone local de `azure-infrastructure` à jour et à arbre propre (le script change de branche).

## Options utiles

- `-NoPublish` : commit local de la partie infra, sans push ni PR, et sans toucher à GitHub.
- `-LinkApi` : second run qui ajoute les `api_accesses` de la SPA (branche `yyyyMMdd-<nom>-link`).
- `-InfraPath`, `-ApiRoot`, `-SpaRoot` : chemins des clones.

## Après l'exécution

- Relire et merger les PR : init api/spa, puis infra.
- OAuth2 : l'API expose le scope `Api<Nom>.All` ; la SPA reçoit `api_identifier_uri` et `groups_to_assign` de `var.apis.api_<nom>`.
- Enchaîner les skills du tableau : `new-api` (squelette, app roles), `new-postgresql-database` si l'API a une base (script `Add-ApiDatabase.ps1`, après merge de la PR infra de l'API), `new-spa` (squelette, second run `-LinkApi` une fois l'apply fait).
