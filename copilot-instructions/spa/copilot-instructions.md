# GitHub Copilot Instructions — SPA React

## Stack technique

- **React 19**
- **TypeScript** (strict mode activé)
- **Vite** (bundler)
- Gestion d'état : mécanismes natifs React — `useState`, `useContext` (pas de librairie externe)
- UI : **Fluent UI** (`@fluentui/react-components`, `@fluentui/react-icons`, `@fluentui/react-nav`)
- Tests : **Vitest** + **React Testing Library**

## Architecture & patterns

Structure hybride "pages feature-sliced" :

```
src/
├── components/   ← composants partagés
├── engine/       ← infrastructure technique (MSAL, appels REST...)
├── layout/       ← structure visuelle de l'application
├── model/        ← modèles de données / types partagés
├── service/      ← services métier et appels API
└── pages/
    ├── depot/        ← composants propres à cette page
    ├── filiales/
    ├── historique/
    └── ...
```

- Composants fonctionnels uniquement — pas de class components
- Custom hooks pour la logique réutilisable (préfixe `use`)
- Les appels API se font depuis `service/` ou `engine/`, jamais directement dans les composants

## Conventions de code

- Nommage : PascalCase pour composants et types, camelCase pour variables/fonctions, UPPER_SNAKE_CASE pour constantes
- Un composant par fichier, le fichier porte le nom du composant
- Toujours typer explicitement les props (interface `{Composant}Props`)
- Préférer `interface` pour les props, `type` pour les unions/intersections
- Utiliser `const` et arrow functions pour les composants
- Pas de `any` — typer toutes les réponses API et les états

## Composants UI

- Utiliser exclusivement les composants **Fluent UI** (`@fluentui/react-components`) — ne pas créer de composant custom si Fluent UI en fournit un équivalent
- Utiliser `@fluentui/react-icons` pour les icônes
- Respecter le thème Fluent UI — pas de styles CSS inline qui court-circuitent le design system

## Services et contrat d'API

- Un appel API se déclare dans `service/` en trois endroits : la classe décorée qui décrit l'appel (méthode HTTP, paramètres), la couche métier qui construit les DTO, et le mock. Les trois suivent le contrat de l'API : un champ ou un paramètre renommé côté API l'est partout.
- Si le dépôt a un script `generate:api` (commande `nutriset-generate-api` du socle `@nutriset/react`), la classe décorée et ses modèles sont générés depuis l'OpenAPI de l'API lancée en local (`/docs/open-api`) : relancer `npm run generate:api` après chaque changement d'API, ne jamais modifier à la main un fichier portant l'en-tête « Généré par nutriset-generate-api ». Un type faux (champ optionnel, binaire) se corrige côté API (`@Schema(requiredMode = REQUIRED)`, `@NotNull`), pas dans le fichier généré. La couche métier et le mock restent écrits à la main et doivent compiler contre les types générés.
- L'API versionne ses endpoints dans l'URL (`/api/v1/...`) : la SPA appelle une version précise et ne migre vers la suivante que dans une évolution dédiée, lorsque l'ancienne route est dépréciée. Elle n'appelle jamais deux versions d'un même endpoint.
- Le mock reproduit les règles de l'API (identifiants, validations, messages), sinon la SPA se comporte autrement en mode maquette.
- Un champ n'est optionnel dans un type que si l'API peut réellement l'omettre, pas pour éviter de corriger des objets de test.
- Une requête de mise à jour qui remplace l'état existant renseigne explicitement chaque champ : un oubli ferait perdre la valeur.
- Une erreur d'API a la forme `{ status, error: { message } }` : réutiliser l'utilitaire existant d'extraction du premier message.
- Supprimer une page supprime aussi sa route, son entrée de menu, ses icônes devenues inutiles et sa mention dans `docs/securite-roles.md`.

## Tests

- Tester le comportement, pas l'implémentation
- Utiliser `screen.getByRole`, `screen.getByText` (pas `getByTestId` en priorité)
- Nommage : `{Composant}.test.tsx`
- Toute fonction pure ajoutée ou modifiée dans `model/` (arbres, calculs, validations) a son test Vitest
- Vérifier avec `npx tsc -b`, `npx vitest run` et `npx oxlint src`. Le code existant produit déjà des avertissements de lint : ne pas en ajouter, ne pas corriger ceux qui sont hors périmètre

## Sécurité

- Ne jamais utiliser `dangerouslySetInnerHTML` sans sanitisation
- Authentification via **MSAL** (géré dans `engine/`) — ne pas manipuler les tokens directement dans les composants
- Variables d'environnement via `import.meta.env.VITE_*`, jamais de secrets côté client

## Autorisation (rôles et permissions)

Détail : `docs/securite-roles.md`. Plan côté API : `docs/plan-securite-api.md`.

- Les **rôles Entra ID** (`ApiControleGestion.*`) n'existent que côté API. La SPA ne les lit **jamais** : pas de décodage de jeton, pas de comparaison de nom de rôle, pas de mapping rôle → fonctionnalité.
- La SPA raisonne uniquement en **permissions** (`deposit:read`, `deposit:write`, `common-labels:write`, `common-label-codes:write`, `subsidiaries:write`), calculées par l'API et reçues via `GET /api/me` (`service.getMe()`). Le catalogue et le mapping rôle → permission sont gérés dans la configuration de l'API.
- Le moteur d'autorisation vient du socle `@nutriset/react` : ne pas le réimplémenter ni l'envelopper dans l'application.

| Besoin | Outil |
| --- | --- |
| Verrouiller une route | `<RequirePermission permission="…">` autour de la page, dans `App.tsx` |
| Masquer une entrée de menu | champ `permission` de l'entrée dans `menu.tsx`, filtré par `filterNavSections(MENU, can)` |
| Masquer ou désactiver une action dans une page | `useCan('…')` |
| Lire l'état des droits | `useAuthorization()` (`ready`, `failed`, `can`) |

Règles :

- **Tout ajout, quel qu'il soit** (fonctionnalité, page, route, entrée de menu, action, bouton, formulaire, appel API, etc.) : demander systématiquement à l'utilisateur, avant d'implémenter, s'il faut **réutiliser une permission existante** (si l'une est pertinente, la proposer explicitement) ou **en créer une nouvelle**. Ne jamais trancher seul, y compris quand l'ajout semble mineur.
- **Toute nouvelle page ou action sensible** doit porter sa permission à deux endroits : l'entrée de menu *et* la route. Masquer le menu seul ne protège rien, l'URL reste atteignable.
- Une route sans verrou est un oubli, pas un choix : toute page métier est enveloppée dans `RequirePermission`.
- **Ne jamais décider avant `ready`** : `can()` renvoie `false` pendant le chargement, ce qui ne signifie pas « refusé ». `RequirePermission` gère déjà cet état ; dans un composant, vérifier `ready` avant d'afficher un refus.
- Un échec de `GET /api/me` n'accorde **aucune** permission. Ne jamais ajouter de repli permissif (« en cas d'erreur, tout autoriser »).
- Les noms de permissions sont des chaînes libres : une coquille compile mais refuse l'accès sans erreur. Les recopier exactement depuis `docs/securite-roles.md` et mettre ce document à jour à chaque nouvelle permission.
- Ces verrous sont **cosmétiques**. L'autorisation effective est celle que l'API applique sur chaque route : toute nouvelle permission côté SPA suppose le verrou correspondant côté API (voir `docs/plan-securite-api.md`).
- Mode maquette (`useMocks`) : `MockApiControleGestion.getMe()` accorde toutes les permissions. Pour tester un parcours restreint, modifier la liste renvoyée par ce mock.

## Configuration

- Seule `VITE_API_URL` est déclarée dans les fichiers `.env.*` ; tout le reste (MSAL, paramètres d'environnement) vient de l'API via `GET {VITE_API_URL}/frontend-config`
- Un paramètre modifiable par les utilisateurs métier se lit et s'écrit par l'API (table + endpoints + écran), jamais dans une constante ou un fichier de la SPA
- Un besoin technique transverse manquant (authentification, autorisation, appels REST, layout) se traite dans le socle `@nutriset/react` (nouvelle version npm), pas par un contournement dans l'application

## Documentation

- Toute nouvelle page ou fonctionnalité est documentée dans `docs/` (un fichier par fonctionnalité dans `docs/fonctionnalites/`) et référencée dans le README, qui reste structuré : description, lancement, configuration, liens vers `docs/`
- Les permissions vont dans `docs/securite-roles.md`, le contrat d'API dans `docs/api.md`
- Le skill `spa-api-end-to-end` décrit la démarche complète

## Format de réponse préféré

Code TypeScript complet avec imports. Inclure les types explicitement. Pas de `any`.
