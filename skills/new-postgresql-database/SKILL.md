---
name: new-postgresql-database
description: "Créer une base PostgreSQL pour une API : base sur le serveur Azure PostgreSQL Flexible (Terraform azure-infrastructure, prod et test), accès de l'identité managée de l'API, dépendance Maven et repositories R2DBC, première migration Flyway, configuration Spring, et base locale de développement (rôles identiques à Azure). Mots-clés : nouvelle base, base de données, PostgreSQL, psqldb, Flyway, R2DBC, base locale, New-LocalDatabase, Terraform, databases/locals.tf."
---

# Base PostgreSQL d'une API

Trois dépôts : `azure-infrastructure`, l'API et `configuration`. L'API doit déjà exister dans `azure-infrastructure` (`terraform/infra/sub-modern-apps-{test,prod}/api/<nom>.modules.tf`), sinon commencer par `new-api`.

## Entrées à demander

- API concernée.
- Clé de la base : minuscules et tirets (ex. `management-controlling`). Proposer le nom de l'API, ne jamais trancher seul.
- La base doit-elle alimenter Fabric (Debezium) ?

## Noms dérivés de la clé

| Élément | Valeur |
|---|---|
| Clé Terraform | clé avec `_` (ex. `management_controlling`) |
| Base Azure | `psqldb-<clé>-test`, `psqldb-<clé>-prod` |
| Configuration Spring | `spring.r2dbc.azure.postgresql.databases.<clé>` |
| Migrations Flyway | `src/main/resources/databases/migration/azure/postgresql/<clé>/` |
| Repository | `@AzurePostgreSQLDatabase(key = "<clé>")` |
| Groupe PostgreSQL | `psqldb-<clé>-<env>-user` |
| Identité applicative | `azure.client.name` de `configuration/spring-config/spring/generated/<app>/application-test.yml` |

## Étape 1 : Terraform et configuration (script)

Le script [Add-ApiDatabase.ps1](./scripts/Add-ApiDatabase.ps1) fait toujours les mêmes modifications, dans des worktrees temporaires sur `origin/main` (les clones ne sont pas touchés), sur la branche `yyyyMMdd-<clé>-database` :

| Dépôt | Modification (prod et test, ou dev/test/prod) |
|---|---|
| `azure-infrastructure` | `databases/locals.tf` : `<clé_tf> = { name = "<clé>-${var.env}" }` sous `psql_nutriset_001.databases` ; `api/<nom>.modules.tf` : référence dans `postgresql_flexible_server_databases` |
| `configuration` | `spring-config/spring/static/api-<nom>/application-{dev,test,prod}.yml` : `spring.r2dbc.azure.postgresql.databases.<clé>.enable-migration: true` |

1. Prérequis : le module de l'API est sur `origin/main` (PR infra de `new-api` mergée).
2. Copilot lance le DryRun et montre le diff :

   ```powershell
   .\.github\skills\new-postgresql-database\scripts\Add-ApiDatabase.ps1 -App <nom> -Key <clé> -DryRun
   ```

3. Le développeur lance la même commande sans `-DryRun` (commit, push et une PR par dépôt ; `-NoPublish` pour un commit local seulement). Le script est rejouable : ce qui existe déjà est ignoré, une branche déjà poussée reprend la PR.
4. Si le script s'arrête sur un cas non prévu (bloc `spring.r2dbc` sans `databases`, module sans fin `}` reconnaissable), faire la modification à la main et le signaler.

Rien d'autre côté infra : `api/locals.tf` génère l'URL R2DBC dans `configuration/spring-config/spring/generated/`, et `scripts/infra/AfterTerraformApply.ps1` crée les rôles PostgreSQL de l'identité managée après l'apply.

## Étape 2 : API

- `pom.xml`, profil `app-dependencies` : dépendance `fr.nutriset.spring.azure:postgresql` (version gérée par le parent `fr.nutriset:api`, ne pas la préciser).
- `@EnableAzurePostgreSQLR2dbcRepositories` sur la classe `*Application`.
- Repositories : interface `IXxxRepository extends AzurePostgreSQLReactiveCrudRepository<XxxEntity, Id>` annotée `@AzurePostgreSQLDatabase(key = "<clé>")` ; entités dans `repository/model/`.
- Migration `V1__<Description>.sql` dans le dossier Flyway, terminée par `-- Rollback :` ; règles Flyway des instructions API. Le `afterMigrate.sql` (réattribution des objets au groupe) est fourni par le socle : ne pas le recréer.
- Ne jamais déclarer l'URL de la base : elle vient de `generated/`.
- README : clé de base, dossier Flyway, tables, section « Base PostgreSQL locale ».

## Étape 3 : base locale de développement

Prérequis : PostgreSQL local (port 5432) et `psql` dans le `PATH`. Le script [New-LocalDatabase.ps1](./scripts/New-LocalDatabase.ps1) reproduit les droits d'Azure : rôle `psql-admins` propriétaire, groupe `<base>-user`, identité applicative et développeurs membres du groupe, mot de passe égal au nom du rôle. Il est rejouable.

```powershell
$env:PGPASSWORD = '<mot-de-passe-admin-postgres>'
.\.github\skills\new-postgresql-database\scripts\New-LocalDatabase.ps1 `
    -ClientName '<azure.client.name de test>' -Database 'psqldb-<clé>-test' -Members 'prenom.nom@onyx-dev.fr'
```

- Le développeur lance la commande lui-même : Copilot ne demande ni ne manipule jamais le mot de passe administrateur.
- Lancement de l'API avec `SPRING_ENV=test` et `spring.r2dbc.azure.postgresql.use-local-server=true` (environnement local du développeur, wiki « Spring - Configuration environnement ») : le socle remplace l'hôte par `localhost`, se connecte avec `azure.client.name` comme login et mot de passe, puis Flyway migre la base.
- Tant que l'apply de test n'est pas fait, `generated/` ne contient ni l'URL ni `azure.client.name` : l'API ne démarre pas, même en local.

## Étape 4 : réplication vers Fabric (si demandée)

Suivre le skill `schema-change-end-to-end` (connecteur Debezium, table `debezium_signals`, module `cdc/`, Event Hub), sur le modèle de `management-controlling`.

## Compte rendu

1. Fichiers modifiés par dépôt (`azure-infrastructure`, API, `configuration`).
2. Actions manuelles dans l'ordre : run réel de `Add-ApiDatabase.ps1`, merge des deux PR, apply test, `git pull` de `configuration`, base locale, déploiement de l'API (Flyway migre au démarrage) ; production seulement sur demande explicite.
3. Ce qui n'a pas pu être vérifié (apply, migration sur Azure).
4. Aucun commit fait par Copilot.
