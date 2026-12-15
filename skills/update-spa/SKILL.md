---
name: update-spa
description: "Faire évoluer une SPA React existante : page, route, entrée de menu, action, formulaire, appel à l'API métier (classe d'API décorée, couche métier, mock), modèle TypeScript, permission, documentation docs/ et tests. Mots-clés : modifier une SPA, nouvelle page, écran, composant, menu, route, RequirePermission, useCan, service, mock, modèle, Fluent UI, docs/securite-roles.md."
---

# Évolution d'une SPA

Les conventions de code sont dans les instructions SPA du dépôt ; ce skill fixe l'ordre et ce qui accompagne le code.

## Délégations

| Situation | Skill |
|---|---|
| L'endpoint, le champ ou la permission n'existe pas encore côté API | `update-api` d'abord (ou `spa-api-end-to-end` pour les deux) |
| Paramètre géré par les utilisateurs métier | table et endpoints dans l'API (`update-api`), écran ici |
| Besoin technique absent du socle `@nutriset/react` | référence « socles et versions » de `spa-api-end-to-end` |

## Étape 1 : lire avant de concevoir

README, `docs/` (`api.md`, `securite-roles.md`, `domaine.md`, `fonctionnalites/`), contrat de domaine (`.github/domains/`), `App.tsx` et `menu.tsx`.

## Étape 2 : décisions à poser

- Permission de chaque ajout (page, action, bouton, appel) : réutiliser une permission existante (en proposer une) ou en créer une. Une nouvelle permission doit exister côté API.
- Version d'endpoint appelée : la SPA appelle une version précise et ne migre vers la suivante que dans une évolution dédiée.

## Étape 3 : exécuter dans cet ordre

1. **Modèle** (`src/model/*.model.ts`) : types fidèles au contrat de l'API ; un champ n'est optionnel que si l'API peut l'omettre.
2. **Classe d'API décorée** de `src/service/` (ex. `ApiControleGestion.ts`) : méthode HTTP, URL versionnée, paramètres.

   Si `package.json` a un script `generate:api`, les étapes 1 et 2 se font par `npm run generate:api` (API lancée en local), sans retouche des fichiers générés ; un type faux se corrige côté API.
3. **Couche métier** (`BusinessService.ts`) : construction des DTO, chaque champ renseigné pour une mise à jour qui remplace l'état.
4. **Mock** : mêmes règles que l'API (identifiants, validations, messages) ; `getMe()` accorde toutes les permissions.
5. **Page** dans `src/pages/<fonctionnalité>/`, composants Fluent UI uniquement.
6. **Route** dans `App.tsx` enveloppée dans `<RequirePermission permission="...">`, **entrée de menu** dans `menu.tsx` avec son champ `permission`, actions masquées par `useCan('...')`.
7. **Tests** Vitest et React Testing Library : comportement de la page, toute fonction pure de `model/`.
8. **Documentation** : `docs/fonctionnalites/<fonctionnalité>.md`, `docs/securite-roles.md` (nom exact de chaque permission), `docs/api.md`, lien depuis le README.

Une page supprimée emporte sa route, son entrée de menu, ses icônes devenues inutiles et sa documentation.

## Étape 4 : vérifier

```powershell
npx tsc -b; npx vitest run; npx oxlint src
```

Ne pas ajouter d'avertissement de lint, ne pas corriger ceux hors périmètre.

## Compte rendu

1. Pages, routes, permissions et appels d'API ajoutés ou modifiés.
2. Dépendances côté API (endpoint, permission dans la configuration) et leur état.
3. Contrat de domaine à mettre à jour dans le dépôt `.github`.
4. Ce qui n'a pas pu être vérifié (parcours réel contre l'API, MSAL).
5. Aucun commit fait.
