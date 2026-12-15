---
name: update-api
description: "Faire évoluer une API Spring WebFlux existante (API métier ou api-proxy) : endpoint, DTO, mapper, service, appel d'un proxy ou d'une API externe, permission, paramètre de configuration, secret Key Vault, migration Flyway, tests, README et version du jar de définition. Mots-clés : modifier une API, nouvel endpoint, DTO, mapper, service, permission, @PreAuthorize, configuration, secret, Key Vault, proxy, Flyway, versionnement, /api/v2, rupture de contrat."
---

# Évolution d'une API

Les conventions de code sont dans les instructions API du dépôt ; ce skill fixe l'ordre, les décisions et ce qui accompagne le code.

## Délégations

| Situation | Skill |
|---|---|
| La SPA évolue avec l'API | `spa-api-end-to-end` (fil conducteur), puis `update-spa` |
| Table ou colonne répliquée vers Fabric, ou lue par le Gold | `schema-change-end-to-end` |
| L'API n'a pas encore de base | `new-postgresql-database` |
| Besoin technique absent d'un socle Maven ou d'un proxy | référence « socles et versions » de `spa-api-end-to-end` |

## Étape 1 : lire avant de concevoir

README de l'API, contrat de domaine (`.github/domains/`), interface `definition/IApiXxx`, fichiers `configuration/spring-config/spring/static/<app>/application-{dev,test,prod}.yml`.

## Étape 2 : classer chaque changement

| Changement | Conséquence |
|---|---|
| Nouvel endpoint | `/api/v1/...`, `@Operation`, `@PreAuthorize` sur une permission, version mineure du jar |
| Champ ou paramètre facultatif ajouté | même URL, version mineure |
| Rupture (renommage, suppression, type, sémantique, validation plus stricte...) | nouvel endpoint `/api/v{n+1}/...`, ancien inchangé et déprécié (« Versionnement des endpoints » des instructions) |
| Correctif sans changement de contrat | version patch |
| Valeur propre à un environnement | dépôt `configuration`, trois fichiers |
| Secret | Key Vault, voir étape 4 |
| Valeur modifiable par les utilisateurs métier | table Flyway, endpoints de lecture et d'écriture, écran SPA |
| Appel d'un autre système | `api-proxy-*` interne par `definition/IApiProxyXxx` ; application externe par `repository/IApiXxx` (`@RestResource`) |
| Table ou colonne | migration Flyway |

## Étape 3 : plan et décisions

Plan par phases avant de coder (règles communes « Plan, modèle et contexte »). Poser les questions, sans trancher :

- permission : réutiliser une permission existante (en proposer une) ou en créer une ;
- nom et forme des champs, compatibilité ou rupture ;
- Flyway : nouveau script ou modification d'un script appliqué, scripts précédents déjà appliqués ou non.

## Étape 4 : exécuter dans cet ordre

1. **Configuration** : permissions ajoutées aux rôles dans les trois environnements (l'API refuse de démarrer sinon), clés, références `${nom-du-secret}`.
2. **Secrets** : dépendance `fr.nutriset.spring.azure:keyvault` dans le profil `app-dependencies` du `pom.xml` si absente ; module Terraform de l'API avec `key_vault = var.key_vault` (test et prod). Création du secret dans le coffre : action manuelle.
3. **pom.xml** : versions des `api-proxy-*` consommés.
4. **Flyway** : script dans `databases/migration/azure/postgresql/<clé>/`, terminé par `-- Rollback :`.
5. **Définition** : interface `IApiXxx`, DTO au même niveau.
6. **Repository ou proxy**, **mapper** MapStruct, **service**, **contrôleur** (`@Operation`, `@PreAuthorize("hasAuthority('...')")`).
7. **Tests** : unitaires (Mockito strict, `StepVerifier`), mapper dans chaque sens, intégration si l'API en a ; pour une rupture, les deux versions.
8. **README** : endpoint → permission, proxies appelés, clés de configuration, tables Flyway ; endpoint déprécié avec son remplacement et ses consommateurs.
9. **Version** du `pom.xml` (semver) dès que le contrat de `definition` change : japicmp la contrôle en CI.

## Étape 5 : vérifier

```powershell
mvn clean verify -P definition          # contrat (japicmp, parent >= 2.4.0) : échec = version du pom à monter
mvn -P app-dependencies,webapp test     # tests + règles ArchUnit + couverture JaCoCo
```

Aucun nouvel avertissement `[WARNING] ArchUnit` sur le code modifié (lister les anciens sans les corriger hors périmètre). Si `clean verify -P definition` échouait déjà à la compilation, le signaler. Un échec antérieur à la modification se compare à l'état d'origine et se signale sans être corrigé hors périmètre.

## Compte rendu

1. Contrat modifié pour la SPA (endpoints, DTO, permissions), à transmettre à `update-spa` le cas échéant.
2. Actions manuelles : secrets dans Key Vault (test `kv-nutriset-003`, prod `kv-nutriset-002`), configuration de production (sur demande explicite seulement), apply Terraform, publication du jar de définition, déploiement.
3. Contrat de domaine à mettre à jour dans le dépôt `.github`.
4. Ce qui n'a pas pu être vérifié.
5. Aucun commit fait.
