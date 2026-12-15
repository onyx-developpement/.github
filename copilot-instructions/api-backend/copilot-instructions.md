# GitHub Copilot Instructions — API Backend (Spring WebFlux)

## Stack technique

- **Java 17** (LTS)
- **Spring Boot 3.x**
- **Spring WebFlux** (programmation réactive, Project Reactor)
- **PostgreSQL** + driver R2DBC réactif
- **Maven** (gestion des dépendances)
- **Packages Maven internes** : groupId préfixé `maven-`, fournis par l'équipe Transverse SI

## Architecture & patterns

- Architecture en couches classique : `definition` (interfaces API) → `controller` (implémentations) → `service` → `repository`
- Reactive streams : utiliser `Mono<T>` et `Flux<T>` de Project Reactor — **ne jamais bloquer** (pas de `.block()`)
- Endpoints avec `@RestController` + `@GetMapping` / `@PostMapping` / etc.
- Repositories réactifs : `ReactiveCrudRepository` ou `R2dbcRepository`

## Conventions de code

- Nommage : camelCase pour variables/méthodes, PascalCase pour classes, UPPER_SNAKE_CASE pour constantes
- **Services** : interface préfixée `I` et suffixe `Service` (ex : `IFinanceService`), implémentation avec suffixe uniquement (ex : `FinanceService`)
- **Repositories** : même convention — interface `IFinanceRepository`, implémentation `FinanceRepository`
- **Définition d'API** : dans le package `definition`
    - L'interface de définition porte le préfixe `I` (ex : `IApiFinance`)
    - Un fichier par DTO, **au même niveau que l'interface** (pas de sous-packages)
    - Tous les DTOs ont le suffixe `DTO` (majuscules, ex : `MailOutlookDTO`, `PipelineDTO`)
    - Les DTOs sont utilisés pour les corps de requête **et** de réponse des opérations GET, PUT, POST
    - Un même DTO peut servir à la fois pour la requête et la réponse (champs non renseignés ignorés à la sérialisation)
- **Contrôleurs** : dans le package `controller`, l'implémentation porte le suffixe `Controller` (ex : `ApiFinanceController`)
- Toujours annoter les endpoints avec `@Operation` (Springdoc OpenAPI)

## Appels vers des APIs externes (RestClient proxy)

Le framework `fr.nutriset.spring.core` (hérité via `fr.nutriset.api`) fournit un proxy RestClient qui crée automatiquement des beans à partir d'interfaces annotées `@RestResource` + `IRestResource`.

**Pattern pour appeler une API externe :**

- Créer une interface `IApiXxx` dans `repository/` annotée `@RestResource(urlConfigKey = "api.xxx.url")` + `IRestResource`, avec les endpoints Spring MVC (`@GetMapping`, `@PostMapping`, etc.) et les types exacts de l'API cible
- Les modèles de requête/réponse de l'API externe sont dans `repository/model/` avec `@Getter @Setter` Lombok
- Pour l'authentification custom, utiliser `specificWebClientConfigs = { XxxWebClientConfig.class }` dans `@RestResource`
    - `XxxWebClientConfig implements SpecificRestResourceWebClientConfig` — ajoute un filtre au `WebClient.Builder`
    - Le filtre d'auth implémente `ExchangeFilterFunction` et ajoute le header `Authorization`
- Le **service** injecte directement l'interface proxy `IApiXxx` — **pas de repository intermédiaire** pour les appels vers des APIs externes
- Le package `repository/` ne contient que l'interface proxy `IApiXxx` et son sous-package `model/`. Les repositories R2DBC (persistance BDD) sont la seule exception légitimant un repository wrapper.

**Exemple (MS Fabric) :**
```
config/FabricClientConfig.java         → ClientSecretCredential bean
config/FabricAuthenticationFilter.java → ExchangeFilterFunction (Bearer token OAuth2)
config/FabricWebClientConfig.java      → SpecificRestResourceWebClientConfig
repository/IApiMsFabric.java           → interface proxy @RestResource
repository/model/                      → modèles de l'API MS Fabric
service/PipelineService.java           → injecte IApiMsFabric directement
```



- Utiliser les composants communs fournis par les packages Maven internes (préfixe `maven-`)
- Ne pas réimplémenter ce qui existe dans ces packages (gestion des erreurs, sécurité, logging, etc.)
- Vérifier d'abord dans les packages communs avant d'ajouter une dépendance externe

## DTOs et modèles

- Utiliser **Lombok** sur tous les DTOs et modèles : `@Getter` et `@Setter`
- **Pas de constructeurs** dans les DTOs (ni all-args, ni no-args explicites)
- Lombok est hérité transitvement via le parent `fr.nutriset:api` → `fr.nutriset:common` — **ne pas le redéclarer dans le `pom.xml`**

## Mappers (MapStruct)

- Toute conversion entre un modèle (`repository/model/`) et un DTO (`definition/`) passe obligatoirement par un **mapper MapStruct**
- Les mappers sont dans le package `mapper/` avec le suffixe `Mapper` (ex : `PipelineMapper`)
- Annotation obligatoire : `@Mapper(componentModel = MappingConstants.ComponentModel.SPRING)`
- Injection par constructeur dans les services, comme n'importe quel bean Spring
- MapStruct est hérité transitvement via `fr.nutriset:api` → `fr.nutriset:common` — **ne pas le redéclarer dans le `pom.xml`**
- Utiliser en priorité les annotations MapStruct : `@Mapping`, `@Mappings`, `@BeanMapping`, `expression`, `ignore`, etc.
- Utiliser `@BeanMapping(ignoreByDefault = true)` plutôt que des `@Mapping(ignore = true)` individuels — seuls les champs explicitement mappés sont renseignés
- Toute conversion de valeur entre deux enums, ou entre un enum et une `String` (ex : statut brut Fabric ↔ enum exposé côté API), doit être implémentée dans le mapper MapStruct correspondant via un **EnumMapping** (`@ValueMapping`/`@ValueMappings`, avec `@InheritInverseConfiguration` pour la conversion inverse), et non par une méthode statique ou un champ ajouté sur l'enum lui-même

**Exemple :**
```java
@Mapper(componentModel = MappingConstants.ComponentModel.SPRING)
public interface PipelineMapper {
    @BeanMapping(ignoreByDefault = true)
    @Mapping(target = "location",      expression = "java(responseEntity.getHeaders().getFirst(...))")
    @Mapping(target = "jobInstanceId", expression = "java(extractLastSegment(...))")
    PipelineDTO toRunPipelineResponse(ResponseEntity<Void> responseEntity);

    default String extractLastSegment(String location) { ... }
}
```

**Conversion enum ↔ enum ou enum ↔ String (EnumMapping) :**
```java
@Mapper(componentModel = MappingConstants.ComponentModel.SPRING)
public interface JobMapper {
    @ValueMappings({
        @ValueMapping(source = "NotStarted", target = "NOT_STARTED"),
        @ValueMapping(source = "InProgress", target = "IN_PROGRESS"),
        @ValueMapping(source = "Completed",  target = "COMPLETED"),
        @ValueMapping(source = "Failed",     target = "FAILED"),
        @ValueMapping(source = "Cancelled",  target = "CANCELLED"),
        @ValueMapping(source = "Deduped",    target = "DEDUPED")
    })
    EJobStatus toEJobStatus(String fabricStatus);

    @InheritInverseConfiguration(name = "toEJobStatus")
    String toFabricStatus(EJobStatus status);
}
```

## Configuration (Spring Config Server)

Toute la configuration des applications est externalisée dans le dépôt `onyx-developpement/configuration`. **Ne jamais mettre de configuration dans `src/main/resources/`** (ni `application.yml`, ni `application-{env}.yml`).

### Structure du dépôt `configuration`

```
spring-config/spring/
├── static/                          ← configuration manuelle (à éditer)
│   ├── application.yml              ← config commune à toutes les apps
│   ├── application-{dev,test,prod}.yml  ← config commune par environnement
│   └── <app-name>/
│       ├── application-dev.yml      ← config spécifique à l'app, env dev
│       ├── application-test.yml
│       └── application-prod.yml
└── generated/                       ← généré par Terraform IaC (ne pas éditer)
    ├── application-{test,prod}.yml  ← variables d'infra communes (KV endpoint, Redis, etc.)
    └── <app-name>/
        ├── application-test.yml     ← client IDs, noms de managed identity, etc.
        └── application-prod.yml
```

### Règles

- **Config commune** (URLs inter-apps, Service Bus topics, etc.) → `static/application-{env}.yml` à la racine
- **Config spécifique** à une app → `static/<app-name>/application-{env}.yml`
- **Variables IaC** (client IDs, client secrets d'enregistrement Azure AD, endpoints infra) → `generated/` — générées automatiquement par Terraform, **ne jamais éditer manuellement**
- **Secrets** → stockés dans Azure Key Vault, référencés dans la config via `${nom-du-secret}` (minuscules avec tirets)

**Exemple de référence à un secret Key Vault :**
```yaml
fabric:
  pipelines:
    etl-commandes:
      workspace-id: ${fabric-etl-commandes-workspace-id}
      item-id: ${fabric-etl-commandes-item-id}
```

### Secrets Key Vault : package `fr.nutriset.spring.azure:keyvault`

Dès que l'API lit un secret Key Vault, ajouter le module du socle dans le profil `app-dependencies` du `pom.xml` s'il n'y est pas (version gérée par le parent `fr.nutriset:api`, ne pas la préciser) :

```xml
<dependency>
    <groupId>fr.nutriset.spring.azure</groupId>
    <artifactId>keyvault</artifactId>
</dependency>
```

- Il charge les secrets du coffre comme propriétés Spring avec l'identité managée (`spring-cloud-azure-starter-keyvault-secrets`) : sans lui, `${nom-du-secret}` n'est pas résolu. Ne pas réimplémenter de client Key Vault.
- Le module Terraform de l'API (`azure-infrastructure`, test et prod) doit porter `key_vault = var.key_vault` : sans lui, `AZURE_KEYVAULT_ENABLED=false` et l'identité n'a pas accès au coffre.
- Le nom du secret est en minuscules avec tirets (Key Vault refuse les points). Le créer dans le coffre (test `kv-nutriset-003`, prod `kv-nutriset-002`) est une action manuelle à lister dans le compte rendu.

## Migrations SQL (Flyway)

- Faire **le moins de scripts de migration possible** pour une évolution donnée : regrouper dans un seul script tout ce qui peut l'être plutôt que de multiplier les fichiers `Vxx__*.sql`.
- Exception : les changements qui nécessitent une séquence nullable → backfill → `NOT NULL` (ajout d'une colonne obligatoire sur une table déjà peuplée) restent découpés en plusieurs scripts successifs, car cette séparation est imposée par la contrainte de disponibilité (pas de verrou long, pas de données invalides).
- Si une migration déjà appliquée doit être modifiée (correction, ajustement de règle, etc.), **toujours demander à l'utilisateur** s'il faut créer un **nouveau script de migration** ou modifier le script existant, avant de faire le choix soi-même.
- Avant de créer une migration qui prolonge une évolution en cours, demander si les scripts précédents de cette évolution sont déjà appliqués (test, production) : c'est ce qui décide entre un nouveau script et un regroupement. Ne jamais regrouper ni renuméroter de lui-même.
- Terminer chaque script par un commentaire `-- Rollback :` qui décrit le retour arrière.
- Un changement de clé (par exemple un code remplacé par un identifiant) suit : colonne nullable, reprise des données, `NOT NULL` et clé étrangère, recréation des index qui dépendent de l'ancienne colonne, puis suppression de l'ancienne colonne.
- Toute modification de schéma touche aussi la réplication (Debezium), l'ingestion bronze→silver, le Gold et la SPA : suivre le skill `schema-change-end-to-end`.

## Contrat d'API

- Renommer ou supprimer un champ de DTO ou un paramètre de requête est une rupture de contrat : elle crée une nouvelle version de l'endpoint (section « Versionnement des endpoints »), l'ancien reste inchangé. La SPA migre dans une évolution distincte (modèle, services, mock).
- Un champ en lecture seule (identifiant, horodatage, indicateur calculé) est mappé en lecture uniquement et ignoré à l'écriture.
- Un champ ajouté à un DTO est ajouté dans chaque sens du mapper qui le concerne ; un champ figé après création n'entre pas dans le mapping de mise à jour.

## Versionnement des endpoints

Une modification compatible ne change pas l'URL ; une rupture crée un nouvel endpoint, pour ne provoquer aucune régression chez les consommateurs.

- **Format** : la version se porte par endpoint, juste après `/api` (`/api/v1/...`, `/api/v2/...`). Une route existante sans numéro vaut v1 implicite et n'est pas renommée. Tout nouvel endpoint et toute nouvelle API commencent explicitement en `/api/v1/...`.
- **Compatible, même URL, version mineure du jar de définition** : nouvel endpoint, nouveau champ de réponse, nouveau champ ou paramètre d'entrée facultatif. Un correctif sans changement de contrat est une version patch.
- **Rupture, nouvel endpoint `/api/v{n+1}/<même ressource>`** : suppression ou renommage d'un champ ou d'un paramètre, changement de type ou de format, paramètre devenu obligatoire, validation plus stricte, changement de sémantique, de code HTTP ou d'erreur, nouvelle valeur d'enum en sortie, changement d'identifiant ou de clé. En cas de doute, traiter comme une rupture et poser la question à l'utilisateur.
- **Ancien endpoint** : comportement et DTO strictement inchangés, `@Deprecated` et `@Operation(deprecated = true)` qui nomment la route de remplacement. Le README indique le remplacement, les consommateurs connus et la condition de retrait.
- **Nouvelle version** : nouveaux DTO si la forme change (suffixe `V2DTO` seulement en cas de collision de nom), logique commune partagée dans le service, les deux versions testées.
- **Retrait d'un endpoint déprécié** : uniquement sur demande explicite, une fois tous les consommateurs migrés (recherche dans l'organisation). C'est une version majeure du jar, comme le renommage d'un package ou d'un artefact.
- **Consommateurs** (API métier, SPA, MES) : ils migrent dans une évolution distincte et n'appellent jamais deux versions d'un même endpoint.
- **Contrôle en CI** (parent `fr.nutriset:api` >= 2.4.0) : japicmp compare le jar de définition à la dernière version publiée et casse le build si la version du pom ne suit pas ces règles (ajout sans version mineure, rupture sans version majeure). Vérifier en local avec `mvn clean verify -P definition` ; ne jamais passer `-Djapicmp.skip`, monter la version du pom.

## Paramétrage métier

- Un paramètre que les utilisateurs métier doivent pouvoir modifier (taux, libellés, seuils, listes de valeurs) n'est ni en dur ni dans la configuration : il est porté par une **table Flyway**, exposé par des **endpoints** de l'API (lecture et écriture, chacun avec sa permission) et modifié depuis un **écran de la SPA**
- La configuration (depôt `configuration`) ne porte que ce qui varie par environnement : URLs, identifiants d'infrastructure, correspondance rôle → permissions
- Détail et checklist : skill `spa-api-end-to-end`

## Orchestration et modèles partagés

- L'API métier **orchestre** les `api-proxy-*` : le service les appelle et assemble le résultat, la SPA ne parle qu'à l'API métier
- Le pattern `repository/IApiXxx` ci-dessus ne s'applique qu'au proxy d'une application externe ; un `api-proxy-*` interne s'utilise par son interface `definition/IApiProxyXxx`
- Un modèle utilisé par plusieurs APIs va dans `fr.nutriset.components:commons` (montée de version, puis mise à jour du BOM). Les modèles JSON propres à la SPA restent dans la SPA
- Un besoin technique absent du socle (gestion des erreurs, sécurité, logging, client) se corrige dans le dépôt Maven concerné avec montée de version, pas par un contournement dans l'API

## Documentation

- Le README de l'API est structuré : description, endpoint → permission, proxies appelés, clés de configuration, tables Flyway, lancement en local
- Chaque endpoint porte `@Operation` ; tout ajout d'endpoint, de permission, de clé de configuration ou de table met à jour le README dans la même modification
- Le contrat du domaine métier (dépôt `.github`, `domains/`) reste la référence transverse : voir le skill `spa-api-end-to-end`

## Gestion des erreurs

- Utiliser `onErrorResume`, `onErrorMap`, `onErrorReturn` dans les chaînes réactives
- Utiliser la classe `RestError` définie dans le package `maven-fr.nutriset.spring` pour formater les réponses d'erreur
- Ne jamais exposer de stack traces dans les réponses API

## Tests

- Tests unitaires : **JUnit 5** + **Mockito** + `StepVerifier` (Reactor Test) pour les flux réactifs
- Tests d'intégration : `@SpringBootTest` avec `WebTestClient`
- Nommage : `{ClasseTestée}Test.java` pour unitaires, `{ClasseTestée}IT.java` pour intégration
- Mockito est en mode strict : une nouvelle dépendance injectée dans un service demande un stub (ou `lenient`) dans les tests existants
- Pour surcharger un stub défini dans `setUp`, utiliser `doReturn(...).when(mock).méthode(...)` : un `when(...)` rappelle le stub existant et peut lever une exception
- `findById` est ambigu (entier ou publisher) : utiliser `any(Integer.class)` dans les stubs
- Un test d'intégration en échec doit être comparé à l'état d'origine avant de l'attribuer à la modification ; s'il échouait déjà, le signaler sans le corriger hors périmètre
- Les règles ArchUnit du socle (`fr.nutriset.spring:archunit-rules`, classe `NutrisetArchitectureTest`) s'exécutent avec les tests (parent >= 2.4.0) : suffixes DTO/Controller/Mapper/Service, packages, `@PreAuthorize` et `@Operation` sur chaque endpoint (endpoint public = `@PreAuthorize("permitAll()")`), aucun `block()`. Une modification ne crée aucun nouvel avertissement `[WARNING] ArchUnit` ; une API sans violation passe `<nutriset.archunit.strict>true</nutriset.archunit.strict>` dans son pom. Lancer seules : `mvn -P app-dependencies,webapp test "-Dtest=NutrisetArchitectureTest"`
- La couverture JaCoCo est produite dans `target/site/jacoco/` et publiée dans Azure DevOps, sans seuil
- **Toujours lancer Maven avec les profils `app-dependencies,webapp`** (ex : `mvn -P app-dependencies,webapp test`), et sous PowerShell mettre les propriétés `-D` entre guillemets (ex : `"-Dtest=!MonTestIT"`), sinon :
    - le profil `app-dependencies` (ce pom) n'étant pas actif par défaut, les dépendances internes manquent à la compilation ;
    - le profil `definition` du parent `fr.nutriset:api`, actif par défaut (`activeByDefault`), force `<skip>true</skip>` sur `testCompile` (utilisé pour publier un jar « définition » sans tests) — seule l'activation explicite du profil `webapp` du parent le désactive.

## Sécurité

- Valider toutes les entrées avec Bean Validation (`@Valid`, `@NotNull`, etc.)
- Secrets dans Key Vault, jamais en dur dans le code ni en clair dans la configuration (voir « Secrets Key Vault »)

### Autorisation : rôles et permissions

L'API est la **seule source de vérité** : le catalogue des permissions et leur rattachement aux rôles sont portés par sa configuration externalisée, la SPA ne duplique aucun mapping.

**Côté API**

- Le mapping `rôle → permissions` est déclaré dans le dépôt `configuration` (jamais dans le code ni dans `src/main/resources`), identique entre environnements. Les noms de rôles sont ceux des app roles du jeton, sans préfixe (ex : `PnlReader`, `PnlContributor`) et s'écrivent donc sans crochets.
- La conversion du jeton (claim `roles` → autorités) et la validation du catalogue au démarrage sont fournies par le module commun d'autorisation (`aad-resource-server`) : ne pas les réimplémenter. Les rôles ne sont **jamais** manipulés dans le code de l'API.
- Les routes se verrouillent par permission avec `@PreAuthorize` sur la méthode du contrôleur (ex : `hasAuthority('xxx:write')`), jamais par rôle (`hasRole`). Toute nouvelle route métier doit porter un verrou explicite : sans annotation, elle reste ouverte à tout utilisateur authentifié.
- Une nouvelle permission = au moins un rôle qui l'accorde dans la configuration, sinon l'application refuse de démarrer.
- **Avant d'ajouter une permission, demander systématiquement à l'utilisateur** s'il faut réutiliser une permission existante (en proposer une si elle est pertinente) ou en créer une nouvelle.
- **Toute nouvelle permission doit toujours être ajoutée dans le dépôt de configuration**, sous `configuration/spring-config/spring/static/<app-name>/application-{dev,test,prod}.yml` (ex : `static/api-controle-gestion/`), clé `spring.security.oauth2.resourceserver.authorization.roles`. Il s'agit d'ajouter la permission **à la liste des rôles** concernés (`AllAdmin`, `PnlAdmin`, etc. sont des rôles, pas des permissions), dans les trois fichiers d'environnement. Ne jamais la déclarer ailleurs (code, `src/main/resources`, fichiers `generated/`). Toute évolution du code qui introduit une permission doit donc s'accompagner de la modification correspondante dans le dépôt `configuration`.
- Le nom d'une permission est le contrat avec la SPA : ne pas le renommer sans coordination.
- `403` si la permission manque (journalisé avec l'identifiant d'appelant, la route et les rôles), `401` si jeton absent, expiré ou audience invalide.

**Côté SPA**

- La SPA ne connaît **que des permissions**, jamais des rôles. Elle ne contient aucun mapping rôle → permission.
- Après authentification, elle appelle `GET /api/me`, qui renvoie notamment `roles` et `permissions`. Les `permissions` sont exactement les autorités qui gardent les routes de l'API ; `roles` est informatif et ne doit pas servir à décider d'un droit.
- Tant que `GET /api/me` n'a pas répondu, ou s'il échoue, aucune permission n'est accordée.
- Masquer ou désactiver un élément d'interface se fait par test sur une permission (ex : `permissions.includes('xxx:write')`), centralisé dans un seul service/hook de droits.
- Ces verrous sont **cosmétiques** : l'autorisation effective est celle appliquée par l'API sur chaque route. La SPA doit gérer les `403` (message explicite) et les `401` (réauthentification).

## Format de réponse préféré

Toujours proposer du code complet et compilable, pas de pseudo-code. Inclure les imports nécessaires.
