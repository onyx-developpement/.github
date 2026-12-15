---
name: new-spa
description: "Créer une nouvelle SPA React avec sa structure complète et son infrastructure Azure : dépôt GitHub, squelette (npm create @nutriset/react-spa), pipelines Azure DevOps, ruleset, modules Terraform prod et test dans azure-infrastructure (App Service, app registration, WAF Fortiweb), accès à l'API métier (api_accesses), frontend-config, permissions, mode maquette et docs/. Mots-clés : nouvelle SPA, nouveau front, créer une SPA, scaffold, react-spa, Terraform, Fortiweb, WAF, pipeline, frontend-config, LinkApi."
---

# Création d'une SPA

Une SPA n'appelle que son API métier : celle-ci doit déjà exister dans `azure-infrastructure`, sinon commencer par `new-api` (ou `new-api-spa` pour créer les deux en un run). Les écrans viennent ensuite avec `update-spa`.

Le script `scripts/New-ApiSpaRepositories.ps1` du dépôt `.github` crée le dépôt GitHub (README, topics, équipe), le squelette sur la branche `yyyyMMdd-init` (`npm create @nutriset/react-spa`), les pipelines ADO, le ruleset, la PR d'init, les modules Terraform prod et test et la PR infra. Un second run `-LinkApi` ajoute l'accès de la SPA à l'API.

## Entrées à demander

Ne jamais deviner une entrée.

| Entrée | Paramètre | Remarque |
|---|---|---|
| Nom | `-Name` | dépôt `spa-<nom>` ; même nom que l'API métier quand la SPA lui est dédiée (`-LinkApi` cherche `api_<nom>`) |
| Exposition Fortiweb | `-WafPreset` | `PartoutSaufOT`, `InterneSaufOT`, `OTUniquement` |
| API métier appelée | aucun | vérifier `var.apis.api_<nom>` dans `azure-infrastructure` |

## Procédure

1. Prérequis : `gh auth login` avec SSO (retirer `GH_TOKEN` s'il est défini), authentification Azure Artifacts pour npm, accès Azure DevOps, clone d'`azure-infrastructure` à jour et propre.
2. Essai à blanc, résultat montré, confirmation, puis sans `-DryRun` :

   ```powershell
   .\scripts\New-ApiSpaRepositories.ps1 -Name <nom> -Only Spa -WafPreset <preset> -DryRun
   ```

3. Une fois la PR infra mergée et appliquée (le `client_id` de l'API n'est connu qu'après l'apply), second run, à blanc puis réel :

   ```powershell
   .\scripts\New-ApiSpaRepositories.ps1 -Name <nom> -LinkApi -DryRun
   ```

## Compléter le squelette

Sur une branche `yyyyMMdd-<sujet>`, en prenant une SPA récente comme référence (`spa-extranet`) :

- `.env.*` : uniquement `VITE_API_URL` (port local de l'API pour `.env.local`).
- API métier : dépendance `fr.nutriset.spring:frontend-api` et clé `frontend-config.app-name: spa-<nom>` dans `configuration/spring-config/spring/static/api-<nom>/application-{dev,test,prod}.yml`. Les valeurs MSAL sont générées par Terraform dans `configuration/spring-config/spa/generated/spa-<nom>/`.
- Autorisation : `GET /api/me` côté API, moteur du socle `@nutriset/react` (`RequirePermission`, `useCan`), aucune route métier sans verrou.
- Mode maquette : mock de la classe d'API, `getMe()` accordant toutes les permissions.
- `docs/` : `securite-roles.md`, `api.md`, `domaine.md`, `fonctionnalites/` ; README structuré (description, lancement, configuration, liens vers `docs/`).
- Domaine : contrat `domains/<nom>/<nom>.md` et `workspaces/<nom>.code-workspace` du dépôt `.github`, topic `domain-<nom>` du dépôt.
- Vérifier : `npx tsc -b; npx vitest run; npx oxlint src`.

## Compte rendu

1. Dépôt, branches et PR créés.
2. Actions manuelles : merge des PR, apply Terraform, second run `-LinkApi` et son apply, redirections de l'app registration si besoin, topics.
3. Skills à enchaîner (`update-spa`, `update-api`).
4. Ce qui n'a pas pu être vérifié (connexion MSAL réelle, pipelines).
5. Aucun commit fait par Copilot en dehors du script lancé par l'utilisateur.
