# Domaine extranet : contrat transverse

État au 2026-12-07. Ce document décrit ce qui est vrai pour ce domaine ; les procédures générales sont dans les skills `spa-api-end-to-end` et `schema-change-end-to-end`. À mettre à jour quand le domaine évolue.

Domaine en création : il remplace l'extranet WebDev (`ExtranetV2`), son webservice WinDev et les routes Extranet du webservice Référentiel, ainsi que l'outil PackingListPAM et le script de QR code WFP. `api-extranet` implémente les endpoints métier ci-dessous (administration, commandes, documents, visibilité, généalogie, liens M3, liasses et routes publiques, utilisateurs clients, packing list) : code local, non commité, non publié ; api-extranet 753 tests passent, api-proxy-m3 162, api-proxy-ion 33, api-proxy-msgraph 20. Aucune validation sur un vrai M3, IDM ou Graph. La SPA (section « SPA (conception) ») est implémentée sur un mock (lots 1 à 8 faits le 2026-12-07, 401 tests jsdom, non commités ; aucun essai navigateur ni contre la vraie API). Les dépôts `api-extranet` et `spa-extranet` existent (branches `20261207-init`, pull requests ouvertes) ; le code de l'API est encore à reporter dans le dépôt cloné. Les points marqués « à valider » sont des questions ouvertes, à lever avant mise en service (voir « Reste à faire avant mise en service »).

## Dépôts du domaine

| Rôle | Dépôt |
|---|---|
| SPA | `spa-extranet` (dépôt créé le 2026-12-07 ; section « SPA (conception) » ; `@nutriset/react` ^1.6.0, port local 4200) |
| API métier | `api-extranet` (squelette local sur le socle Maven spring 2.16.0 et le parent 2.3.29 ; port 7028, debug 5028 ; base PostgreSQL `extranet`) |
| Proxies appelés | `api-proxy-m3`, `api-proxy-ion` (IDM), `api-proxy-msgraph` (invitations B2B et groupe Entra ; profil et photo via le module `entraid-user-profile`) |
| Module Maven `/me` | `fr.nutriset.repositories:entraid-user-profile` (dépôt `maven-fr.nutriset.repositories` 1.6.0, importé par le parent `fr.nutriset:api` 2.3.29) |
| API publiée vers le WFP | `api-wfp` (POC, plus appelée : sa route publique `GET /api/packing-lists/{SI}` reste la cible des QR codes ; le stockage des packing lists ira dans `api-extranet`) |
| Configuration | `configuration` (`spring-config/spring/static/api-extranet/`) |

## Règles métier à respecter

- **Périmètre client :** un utilisateur sans `customers:all:read` ne voit que les commandes de ses numéros client M3 (CUNO, rattachés à l'utilisateur dans la base d'`api-extranet`). Le filtrage est fait par l'API ; une commande hors périmètre répond 404.
- **Visibilité des documents :** un document est visible d'un client si son type est visible par défaut, sauf exception posée sur le document, qui l'emporte. Un type est masqué par défaut. Sans `customers:all:read`, l'API ne renvoie ni ne sert jamais un document masqué, y compris dans une liasse.
- **Données internes :** généalogie, lots de matières premières, fournisseurs et liens M3 ne sont jamais renvoyés à un client.
- **Documents qualité :** recherchés dans IDM par numéro de lot (`M3_BatchNumber`) des lots de produits finis livrés sur la commande ; les autres types par numéro de commande ; la facture client par numéro de facture (une facture appartient à la commande dont le numéro est préfixe du numéro de facture).
- **Généalogie :** multi-niveaux (produit fini vers matières premières), lue par transactions MI M3 ; `api-proxy-m3` renvoie un tableau de racines, profondeur max 10 (`genealogy.max-depth`), 4 appels simultanés au plus.
- **Liasse partagée :** sélection libre de documents, créée par un interne seulement ; le lien porte un jeton signé avec expiration ; la page publique `/share` ne demande pas de connexion et ne sert que les documents du jeton.
- **Langue :** préférence stockée par utilisateur par l'API, défaut = langue du navigateur ; FR et EN. Les libellés métier (types, catégories, statuts) sont en base en FR et EN et résolus selon `Accept-Language`. PDF et e-mails dans la langue de la requête ; l'Excel de packing list reste en anglais.
- **Packing list WFP :** réservée aux internes, pour les clients WFP (`CRS610MI SearchCustomer`, `SQRY 'SDST:005'`). Identifiant = SI = `CUOR` de la commande (`OIS100MI GetHead`), espaces retirés. Chaque génération produit l'Excel avec QR code. La publication du JSON via `api-wfp` (POC) est débranchée depuis le 2026-12-11 : le stockage des packing lists doit être fait dans `api-extranet` (à concevoir). Données lues par transactions MI uniquement, jamais en SQL.
- **Commandes affichées :** une commande de statut différent de 77 est affichée si son statut figure dans la table des statuts affichés. Une commande au statut 77 (facturée) reste affichée tant que la date du jour ne dépasse pas l'échéance la plus tardive de ses factures plus le délai de recouvrement (paramètre `DELAIS_RECOUVREMENT`, en jours).
- **Recherche par facture :** une commande se retrouve aussi par numéro de facture, toujours dans le périmètre client de l'utilisateur. Un interne sans numéro client utilise la route proxy `GET /api/v1/invoices/{invoiceNumber}/customer-orders` (OIS350MI) ; un client parcourt les commandes de son périmètre, une facture hors périmètre donne une liste vide sans aucune information sur la commande. Le 400 `orders.search-criteria-required` ne subsiste que sans `customerNumber` ni `q`.
- **Livraisons :** une ligne par ligne de commande, avec quantité commandée, quantité livrée et date prévue d'arrivée (ETA).
- **JSON de packing list :** les clés et leur ordre restent ceux de l'existant, y compris la première clé `esDern` (`<commande>-<numéro de livraison>`) ; `wfpSiNumber` garde l'espace du SI, seul le nom du fichier publié le retire.
- **Paramètres métier en base :** statuts de commande affichés, délai de recouvrement, règles de packing list (poids de palette, nombre maximum de palettes par conteneur, unités) ; jamais en dur ni dans `configuration`.

## Contrat API et SPA

Permissions et rôles (mapping dans `configuration`, `static/api-extranet/application-{dev,test,prod}.yml`) ; `AllAdmin` porte toutes les permissions :

| Permission | Usage | ExtranetInternal | ExtranetAdmin | ExtranetCustomer |
|---|---|---|---|---|
| `orders:read` | commandes, fiche, lignes et livraisons, factures | x | x | x |
| `documents:read` | liste, téléchargement, liasse ZIP | x | x | x |
| `customers:all:read` | tous les clients et les documents masqués | x | x | |
| `genealogy:read` | généalogie des lots | x | x | |
| `m3-links:read` | liens vers M3 (bookmarks Infor OS) | x | x | |
| `bundles:share` | création d'un lien de partage de liasse | x | x | |
| `documents:visibility:write` | exception de visibilité d'un document | x | x | |
| `document-types:write` | types et catégories de documents, visibilité par type | | x | |
| `customer-users:write` | utilisateurs clients (invitation B2B, CUNO) | | x | |
| `settings:write` | paramètres métier | | x | |
| `packing-list:generate` | génération de la packing list | x | x | |

- **Profil de l'utilisateur (implémenté le 2026-12-07, remplace le `/me` du socle `aad-resource-server`, retiré de la 2.16.0) :** module `fr.nutriset.repositories:entraid-user-profile` (1.6.0, 20 tests), actif dès qu'il est en dépendance (scan `fr.nutriset`), sans propriété ; classes `EntraId*` (noms distincts pour éviter les conflits de beans avec les services d'une API). Il dépend de `api-core` en `provided` (`ForbiddenException(code, reason)` exige le socle ≥ 2.14.0) : `repositories` compile contre le socle 2.15.0 (`fr.nutriset.spring.version`). `GET /api/v1/me` → `id` (`oid`), `displayName`, `mail` (profil Graph via `api-proxy-msgraph` 1.0.3, la version d'`api-controle-gestion` ; repli WARN sur les claims `name`/`preferred_username` et `email` si Graph échoue), `roles` (claim `roles`), `permissions` (droits Spring Security), plus les champs des `IMeContributor`. `GET /api/v1/me/photo` → flux JPEG, 404 sans photo. Seuls les jetons utilisateur (claims `scp` et `oid` présents) sont acceptés : un jeton d'application répond 403 `me.user-token-required` sur les deux routes (décision du 2026-12-07). Aucune dépendance au socle `aad-resource-server`. Le message d'erreur est traduit par les clés `error.me.user-token-required` et `error.me.photo-not-found` du `messageSource` de l'API (à ajouter dans chaque API consommatrice ; `api-extranet` les a, vérifiées par `ErrorMessagesTest`). Le client `IApiProxyMsGraph` de la librairie n'a pas de `aadOAuthClientRegistrationId` : il appelle le proxy sans jeton, comme les autres clients d'`api-extranet`. `spring.security.oauth2.resourceserver.me.enabled` est supprimé des `application-{dev,test,prod}.yml` d'`api-extranet`. `api-extranet` garde son client local `IApiProxyMsGraph` pour les invitations et les groupes (absents de la 1.0.3 ; beans nommés par nom qualifié, pas de conflit).
- **Endpoints :** tous en `/api/v1/...` ; `GET /api/v1/me` (module `entraid-user-profile`) enrichi par `ExtranetMeContributor` des champs `language` (null sans préférence), `userType` (`internal` si l'utilisateur a `customers:all:read`, sinon `customer`) et `customerNumbers` (CUNO, vide pour un interne) ; `PUT /api/v1/me/preferences` (`{"language"}`, sans permission : tout utilisateur authentifié, identifiant lu dans le jeton ; 400 `language.unsupported` si la langue n'est pas dans `nutriset.i18n.supported-languages`). Tables Flyway `user_preference` et `user_customer`.
- **Appels aux proxies :** `api-proxy-m3` (commandes, lignes, livraisons, factures, lots, généalogie, expéditions, clients WFP) ; `api-proxy-ion` (recherche et contenu des documents IDM) ; `api-proxy-msgraph` (invitation des utilisateurs clients, ajout au groupe Entra). Appels anonymes (décision du 2026-12-11 : aucun jeton, ni secret ni identité managée ; les proxies n'ont pas de serveur de ressources). `api-wfp` n'est plus appelée. Aucun e-mail n'est envoyé par l'extranet (décision du 2026-12-04) : le lien d'une liasse est copié par l'interne.
- **Routes ajoutées à `api-proxy-m3` (locales, non publiées, champs de sortie à vérifier sur M3) :** `GET /api/v1/customers/{cuno}/customer-orders` (OIS100MI LstHead), `/customer-orders/{co}/text` (GetHeadText), `/customer-orders/{co}/delivery-address` (GetAddress, ADRT 01), `/customer-orders/{co}/invoice-headers` (OIS350MI LstInvHeadByCo), `/invoices/{invoiceNumber}/customer-orders` (OIS350MI LstInvLines puis OIS100MI GetHead, hypothèse non vérifiée sur M3 : transaction et champs `EXIN`/`ORNO` à confirmer), `/stock-transactions?lotNumber=&transactionType=&itemNumber=` (MWS070MI LstTransBalID), `/customers?query=` (CRS610MI SearchCustomer), `/facility/{facility}/items/{productId}/manufacturing-orders/{mo}/materials` (MDBREADMI LstMWOMAT00A). Aucune permission.
- **`api-proxy-msgraph` :** `POST /api/v1/invitations` (corps `invitedUserEmailAddress`, `inviteRedirectUrl`, `invitedUserDisplayName`, `sendInvitationMessage` ; réponse 201 `invitedUserId`, `inviteRedeemUrl`) ; `POST /api/v1/groups/{groupId}/members` (corps `userId`, 204 ; ajoute l'utilisateur invité au groupe Entra lié au rôle `ExtranetCustomer`, un utilisateur déjà membre n'est pas une erreur). Droits Graph `User.Invite.All` et `GroupMember.ReadWrite.All` à accorder avec consentement administrateur (action manuelle) ; routes sans `@PreAuthorize` comme les autres routes du proxy.
- **`api-wfp` (abandonné le 2026-12-11) :** la route `PUT /api/v1/packing-lists/{si}` (branche `20261208-packing-list` d'`api-wfp`, non fusionnée, et configuration non suivie `static/api-wfp/`) n'est plus utilisée ; `api-wfp` est un POC, son `GET /api/packing-lists/{orderId}` public reste inchangé.

### Tables (base `extranet`, Flyway `src/main/resources/databases/migration/azure/postgresql/extranet/`)

| Table | Script | Contenu | Ancienne table HFSQL |
|---|---|---|---|
| `user_preference` | V1 | langue préférée par `oid` | `Utilisateur.LangueUtilisateur` |
| `user_customer` | V1 | CUNO d'un utilisateur client (périmètre) | `Utilisateur.CunoM3` |
| `document_category` | V2 | `code`, `label_fr`, `label_en`, `sort_order`, `active` | `CategorieDocument` |
| `document_type` | V2 | `code` = entité IDM, `category_id` (nullable), libellés FR/EN, `search_criterion` (`ORDER`, `BATCH`, `INVOICE`), `search_attribute` (attribut IDM), `resource_name_pattern`, `visible_to_customer` (défaut `false`), `sort_order`, `active` | `TypeDocumentM3` |
| `document_visibility_exception` | V2 | `document_id` (pid IDM), `document_type_code`, `visible`, auteur, date | `DocumentVisible` (liste blanche → `visible = true`) |
| `order_status` | V2, V3 | `code` ORST, libellés FR/EN (seuil : plus grand code libellé ≤ statut), `displayed` (correspondance exacte) | `StatutCommandes` + libellés codés en dur |
| `order_type` | V2, V3 | `code` ORTP, libellés FR/EN | libellés codés en dur |
| `business_setting` | V2, V3 | `setting_key`, `value`, `value_type` (`INTEGER`, `DECIMAL`, `STRING`, `BOOLEAN`), `unit`, descriptions FR/EN | `Parametrage` |
| `packing_list_item_unit` | V2, V3 | unité MITAUN propre à un article | PackingListPAM (en dur) |
| `customer_user` | V2 | utilisateur client invité : `user_id` (oid), `email`, `display_name`, `active`, invitation | `Utilisateur` |
| `shared_bundle` | V2 | liasse : `id` UUID, `label`, `recipient_email`, `language`, créateur, `expires_at`, révocation | `Telechargement` |
| `shared_bundle_document` | V2 | documents d'une liasse : `document_id`, `document_type_code`, `order_number`, `file_name`, `sort_order` | `FichierTelechargement`, `GroupeTelechargement` |

- **Paramètres (`business_setting`, V3) :** `DELAIS_RECOUVREMENT` (jours, valeur `NULL` jusqu'à la reprise HFSQL, phase 7), `PACKING_LIST_PALLET_WEIGHT_KG` = 22, `PACKING_LIST_MAX_PALLETS_PER_CONTAINER` = 21, `PACKING_LIST_DEFAULT_UNIT` = `001`, `PACKING_LIST_FALLBACK_UNITS_PER_CARTON` = 15, `PACKING_LIST_WFP_PACK_TYPE` = `C23`, `BUNDLE_VALIDITY_DAYS_DEFAULT` = 30 et `BUNDLE_VALIDITY_DAYS_MAX` = 90 (validés). Les clés sont créées par Flyway ; l'API ne fait que les lire et les modifier.
- **Données de référence reprises en phase 7 (pas dans V3) :** statuts affichés (`order_status.displayed`), valeur de `DELAIS_RECOUVREMENT`, catégories et types de documents IDM (y compris les trois types à recherche spécifique `M3_CustomerInvoice`, `M3_Quality`, `External_analysis_report`), exceptions de visibilité. Tant qu'aucun statut n'est affiché ni aucun type actif, l'API renvoie des listes vides ; les tests créent leurs propres données. Règles : section « Reprise des données HFSQL (phase 7) ».
- **FCR :** document ordinaire, trié comme les autres ; pas de reprise de `DateFCRCommande` ni de la logique INI de l'ancien site (décision du 2026-12-04).
- **Pas de journal d'accès :** l'ancien système n'en avait pas (date de création du lien seulement).
- **Visibilité effective d'un document :** `document_visibility_exception.visible` si l'exception existe, sinon `document_type.visible_to_customer`. Une entité IDM absente de `document_type` ou d'un type inactif n'est jamais recherchée.

### Endpoints métier

Conventions : erreurs `RestError` avec `code` (clé i18n `error.<code>`) ; libellés résolus selon `Accept-Language` ; 401 sans jeton, 403 sans la permission. Une commande hors périmètre client répond 404 `order.not-found`. Un document masqué ou hors commande répond 404 `document.not-found` à un utilisateur sans `customers:all:read`. Les indisponibilités de M3, d'IDM, d'ION ou de Graph répondent 502 `m3.unavailable`, `idm.unavailable`, `ion.unavailable` ou `graph.unavailable`. Plus d'erreur `wfp.unavailable` depuis que la publication vers `api-wfp` est débranchée (2026-12-11).

**Commandes**

| Méthode et chemin | Permission | Paramètres | Réponse | Erreurs | Appels proxy |
|---|---|---|---|---|---|
| `GET /api/v1/orders` | `orders:read` | `customerNumber` (facultatif ; ignoré hors périmètre pour un client), `q`, `criterion` = `ALL` (défaut), `ORDER_NUMBER`, `CUSTOMER_REFERENCE` (CUOR, casse et espaces ignorés), `INVOICE_NUMBER` | `OrderSummaryDTO[]` : `orderNumber`, `customerNumber`, `customerReference`, `orderType` {`code`, `label`}, `status` {`code`, `label`}, `orderDate`, `requestedDeliveryDate` | 400 `orders.search-criteria-required` (interne sans `customerNumber` ni `q`), 400 `orders.invalid-criterion`, 502 `m3.unavailable` | m3 `GET /api/v1/customers/{cuno}/customer-orders` par CUNO ; `.../customer-orders/{co}/invoice-headers` pour les statuts 77 et la recherche par facture ; interne sans client : m3 `GET /api/v1/customer-orders?query=` (référence) et `GET /api/v1/invoices/{invoiceNumber}/customer-orders` (facture) |
| `GET /api/v1/orders/{orderNumber}` | `orders:read` | | `OrderDTO` : champs du résumé + `customerName`, `destinationCountry` (CUA4), `invoices` [{`invoiceNumber`, `invoiceDate` (absente : non exposée par le proxy), `dueDate`}] | 404 `order.not-found` | m3 `GET /api/v1/customer-orders/{co}`, `.../delivery-address`, `.../invoice-headers` |
| `GET /api/v1/orders/{orderNumber}/lines` | `orders:read` | | `OrderLineDTO[]` : `lineNumber`, `lineSuffix`, `itemNumber`, `itemName`, `orderedQuantity`, `deliveredQuantity`, `unit`, `status`, `estimatedArrivalDate` | 404 `order.not-found`, 502 `m3.unavailable` | m3 `GET /api/v1/customer-orders/{co}/lines` (ETA incluse) |
| `GET /api/v1/orders/{orderNumber}/lots` | `orders:read` | | `DeliveredLotDTO[]` : `lotNumber`, `itemNumber`, `quantity`, `deliveryNumber`, `expirationDate` (lots de produits finis livrés, sans donnée fournisseur) | 404 `order.not-found`, 502 `m3.unavailable` | m3 `GET /api/v1/customer-orders/{co}/stock-transactions?transactionType=31`, `GET /api/lots/{lot}` |
| `GET /api/v1/customers` | `customers:all:read` | `query` | `CustomerDTO[]` : `customerNumber`, `name` | | m3 `GET /api/v1/customers?query=` |

Statuts : une commande est listée si `order_status.displayed` est vrai pour son statut ; au statut 77, si la date du jour ≤ échéance la plus tardive de ses factures + `DELAIS_RECOUVREMENT` (0 si non renseigné). La règle s'applique à tous les utilisateurs (à valider). Le filtre, le tri et la recherche fine sont faits par la SPA sur la liste renvoyée.

**Documents et visibilité**

| Méthode et chemin | Permission | Paramètres | Réponse | Erreurs | Appels proxy |
|---|---|---|---|---|---|
| `GET /api/v1/orders/{orderNumber}/documents` | `documents:read` | | `DocumentDTO[]` : `id` (pid IDM), `fileName`, `typeCode`, `typeLabel`, `categoryCode`, `categoryLabel`, `lotNumber`, `invoiceNumber`, `createdAt` ; pour un interne seulement : `visibleToCustomer`, `visibilitySource` (`TYPE`, `EXCEPTION`) | 404 `order.not-found`, 502 `m3.unavailable`, 502 `idm.unavailable` | m3 lots livrés (TTYP 31) et `invoice-headers` ; ion `GET /api/v1/idm/items?query=` par type actif, lots par paquets de 20 |
| `GET /api/v1/orders/{orderNumber}/documents/{documentId}/content` | `documents:read` | | flux binaire, `Content-Disposition` avec `fileName` | 404 `order.not-found`, 404 `document.not-found`, 502 `idm.unavailable` | ion `GET /api/v1/idm/items/{pid}` (contrôle : entité connue, valeur de l'attribut de recherche ∈ clés de la commande, visibilité), `GET /api/v1/idm/items/{pid}/resource` |
| `POST /api/v1/orders/{orderNumber}/documents/archive` | `documents:read` | corps `{"documentIds": [...]}` | `application/zip` `<orderNumber>.zip` | 400 `documents.empty-selection`, 400 `documents.selection-too-large`, 404 `order.not-found`, 404 `document.not-found` | idem contenu, par document |
| `PUT /api/v1/documents/{documentId}/visibility` | `documents:visibility:write` | corps `{"visible": true\|false}` | `DocumentVisibilityDTO` : `documentId`, `visible`, `typeDefault`, `updatedBy`, `updatedAt` | 404 `document.not-found`, 400 `document-type.unknown`, 502 `idm.unavailable` | ion `GET /api/v1/idm/items/{pid}` (type d'entité) |
| `DELETE /api/v1/documents/{documentId}/visibility` | `documents:visibility:write` | | 204 (retour à la visibilité du type) | | |

Noms de fichier : facture `<EXIN> INVOICE.pdf` ; rapport d'analyse externe `External analysis report - Batch <lot> - <pid>.pdf` (le fournisseur, `M3_SupplierNumber`, n'est ajouté au nom que pour un interne) ; autres : `RESOURCENAME` IDM, `resource_name_pattern` appliqué aux types `BATCH` seulement. Tri : `sort_order` de la catégorie, puis du type, puis nom de fichier.

**Généalogie et liens M3 (internes)**

| Méthode et chemin | Permission | Paramètres | Réponse | Erreurs | Appels proxy |
|---|---|---|---|---|---|
| `GET /api/v1/orders/{orderNumber}/genealogy` | `genealogy:read` | | `GenealogyNodeDTO[]` (racines = lots de produits finis livrés) : `lotNumber`, `itemNumber`, `itemName`, `manufacturingOrder`, `expirationDate`, `supplierNumber`, `supplierName`, `supplierLotNumber`, `m3Url` (si `m3-links:read`), `children` | 404 `order.not-found` | m3 `GET /api/v1/customer-orders/{co}/genealogy` (à ajouter, arbre avec liens parent-enfant) |
| `GET /api/v1/orders/{orderNumber}/m3-links` | `m3-links:read` | | `M3LinkDTO[]` : `target` (`ORDER`, `LOT`, `ITEM`), `key`, `url` | 404 `order.not-found`, 502 `m3.unavailable`, 502 `ion.unavailable` | ion `GET /api/metadata/context-url/M3` (`IApiProxyIon.getContextUrl`) ; l'URL est composée par `M3LinkBuilder`, sans le composant ion |

Bookmarks : lot `bookmark?MMS235&MILOMA&LMCONO,<cono>,LMITNO,<itno>,LMBANO,<bano>&2&E&MMS235/E` et article `bookmark?MMS001&MITMAS&MMCONO,<cono>,MMITNO,<itno>&2&E&MMS001/E` (repris d'`api-proxy-m3`) ; commande `bookmark?OIS100&OOHEAD&OACONO,<cono>,OAORNO,<commande>&2&E&OIS100/E` (hypothèse à vérifier sur M3). CONO = `extranet.m3.company-number` (100 par défaut dans le code).

**Liasses partagées**

| Méthode et chemin | Permission | Paramètres | Réponse | Erreurs | Appels proxy |
|---|---|---|---|---|---|
| `POST /api/v1/bundles` | `bundles:share` | corps `BundleCreateDTO` : `label`, `documents` [{`orderNumber`, `documentId`}], `expiresAt` (défaut et plafond : paramètres `BUNDLE_VALIDITY_DAYS_*`), `recipientEmail` (facultatif, mémo : aucun e-mail n'est envoyé) | 201 `BundleDTO` : `id`, `label`, `url`, `expiresAt`, `createdAt`, `createdByName`, `recipientEmail`, `revokedAt`, `documents` [{`documentId`, `orderNumber`, `fileName`, `typeCode`}] | 400 `bundle.empty-selection`, 400 `bundle.expiry-invalid`, 400 `bundle.document-not-visible` (document masqué aux clients), 400 `documents.selection-too-large`, 404 `order.not-found`, 404 `document.not-found`, 502 `idm.unavailable`, 502 `m3.unavailable` | ion `GET /api/v1/idm/items/{pid}` |
| `GET /api/v1/bundles` | `bundles:share` | `mine` (défaut `true`), `includeInactive` (défaut `false`) | `BundleDTO[]` | | |
| `GET /api/v1/bundles/settings` | `bundles:share` | | `BundleSettingsDTO` : `defaultValidityDays` (ramené à `maxValidityDays` s'il le dépasse), `maxValidityDays` (paramètres `BUNDLE_VALIDITY_DAYS_*`) | | |
| `GET /api/v1/bundles/{id}` | `bundles:share` | | `BundleDTO` | 404 `bundle.not-found` | |
| `DELETE /api/v1/bundles/{id}` | `bundles:share` | | 204 (révocation, ligne conservée ; idempotent) | 404 `bundle.not-found` | |
| `GET /api/v1/public/bundles/{token}` | aucune (public) | | `PublicBundleDTO` : `label`, `expiresAt`, `documents` [{`documentId`, `orderNumber`, `fileName`, `typeLabel`, `categoryLabel`}] | 404 `bundle.not-found` (jeton invalide compris), 410 `bundle.revoked` (testé avant l'expiration), 410 `bundle.expired` | |
| `GET /api/v1/public/bundles/{token}/documents/{documentId}/content` | aucune | | flux binaire | idem + 404 `document.not-found` | ion `GET /api/v1/idm/items/{pid}/resource` |
| `GET /api/v1/public/bundles/{token}/archive` | aucune | | `application/zip` | idem | idem |

Seul `GET` est ouvert sous `/api/v1/public/**`. Jeton : JWS HS256 `{sub: <id>, exp: <expires_at>}`, clé en Key Vault référencée par `configuration` (jamais en clair) ; non stocké, recalculable pour `BundleDTO.url` (`<URL SPA>/share?token=...`). À chaque accès public : signature, existence, non révoquée, non expirée, et visibilité effective de chaque document (un document devenu masqué est omis).

**Administration**

| Méthode et chemin | Permission | Corps | Réponse | Erreurs |
|---|---|---|---|---|
| `GET /api/v1/document-categories` ; `POST` ; `PUT /{id}` | `document-types:write` | `DocumentCategoryDTO` : `code`, `labelFr`, `labelEn`, `sortOrder`, `active` | `DocumentCategoryDTO` (+ `id`) | 404 `document-category.not-found`, 409 `document-category.code-exists` |
| `GET /api/v1/document-types` ; `POST` ; `PUT /{id}` | `document-types:write` | `DocumentTypeDTO` : `code`, `categoryId`, `labelFr`, `labelEn`, `searchCriterion`, `searchAttribute`, `resourceNamePattern`, `visibleToCustomer`, `sortOrder`, `active` | `DocumentTypeDTO` (+ `id`) | 404 `document-type.not-found`, 409 `document-type.code-exists`, 400 `document-type.invalid-search-criterion`, 400 `document-category.not-found` (`categoryId` inconnu) |
| `GET /api/v1/order-statuses` ; `PUT /{code}` (création ou mise à jour) ; `DELETE /{code}` | `settings:write` | `OrderStatusDTO` : `labelFr`, `labelEn`, `displayed` | `OrderStatusDTO` (+ `code`) | 400 `order-status.invalid-code`, 400 `order-status.invalid-labels` |
| `GET /api/v1/order-types` ; `PUT /{code}` ; `DELETE /{code}` | `settings:write` | `OrderTypeDTO` : `labelFr`, `labelEn` | `OrderTypeDTO` (+ `code`) | 400 `order-type.invalid-code` |
| `GET /api/v1/settings` ; `PUT /{key}` | `settings:write` | `{"value"}` | `BusinessSettingDTO` : `key`, `value`, `valueType`, `unit`, `description` | 404 `setting.not-found`, 400 `setting.invalid-value` |
| `GET /api/v1/packing-list/item-units` ; `PUT /{itemNumber}` ; `DELETE /{itemNumber}` | `settings:write` | `{"unitCode"}` | `PackingListItemUnitDTO` : `itemNumber`, `unitCode` | 400 `packing-list-item-unit.invalid` |
| `GET /api/v1/customer-users` (`customerNumber` facultatif) | `customer-users:write` | | `CustomerUserDTO[]` : `userId`, `email`, `displayName`, `active`, `customerNumbers`, `invitedAt` | |
| `POST /api/v1/customer-users` | `customer-users:write` | `email`, `displayName`, `customerNumbers` | 201 `CustomerUserDTO` | 409 `customer-user.already-exists`, 400 `customer.not-found`, 502 `graph.unavailable` | msgraph `POST /api/v1/invitations` puis `POST /api/v1/groups/{groupId}/members` (groupe Entra du rôle `ExtranetCustomer`, identifiant dans `configuration`) ; m3 `GET /api/v1/customers?query=` (contrôle des CUNO) |
| `PUT /api/v1/customer-users/{userId}` | `customer-users:write` | `displayName`, `active`, `customerNumbers` | `CustomerUserDTO` | 404 `customer-user.not-found`, 400 `customer.not-found` | m3 `GET /api/v1/customers?query=` |

`POST` renvoie 201, `DELETE` 204 (idempotent). Un `customer_user` inactif n'a plus de périmètre (`customerNumbers` vide dans `/api/v1/me`, aucune commande). Désactivation = base seulement : l'utilisateur n'est pas retiré du groupe Entra. Création sans transaction (instructions SQL uniques) : si l'ajout au groupe échoue, 502 `graph.unavailable` et rien en base ; la relance est possible. Les libellés d'administration sont renvoyés dans les deux langues (`labelFr`, `labelEn`).

**Packing list WFP**

| Méthode et chemin | Permission | Réponse | Erreurs | Appels proxy |
|---|---|---|---|---|
| `POST /api/v1/orders/{orderNumber}/packing-list` | `packing-list:generate` | Excel (`application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`) avec QR code de l'URL `https://wfp.api.nutriset.fr/api/packing-lists/{SI sans espaces}` | 404 `order.not-found`, 400 `packing-list.si-missing` (CUOR vide), 400 `packing-list.si-invalid`, 400 `packing-list.not-wfp-customer`, 409 `packing-list.no-delivery`, 409 `packing-list.delivery-data-missing`, 502 `m3.unavailable` | m3 `customer-orders/{co}` (CUOR), `customers?query=SDST:005`, `customer-orders/{co}/stock-transactions?transactionType=31` (DLIX, lot, article, quantité), `deliveries/{dlix}`, `shipments/{conn}` (scellé, tare, conteneur), `lots/{lot}` (EXPI), unités d'article `items/{item}/alternate-units` (MMS015MI) |

Règles appliquées à partir de `business_setting` et `packing_list_item_unit` : poids brut et VGM + `PACKING_LIST_PALLET_WEIGHT_KG` × palettes, palettes = nombre de transactions du conteneur, plafonné à `PACKING_LIST_MAX_PALLETS_PER_CONTAINER`, cartons = quantité / COFA de l'unité de l'article arrondie HALF_UP (sinon `PACKING_LIST_FALLBACK_UNITS_PER_CARTON`), sachets = quantité / COFA de l'unité `SCH` (0 si l'article n'a pas d'unité `SCH`), `wfpPackType` = `PACKING_LIST_WFP_PACK_TYPE`. Clés et ordre du JSON : ceux de `qrcode_packinglistpam/7800015661B.json` (`esDern` en premier) ; le test compare le JSON produit à ce fichier (données simulées). Le JSON n'est plus publié : `PackingListService.prepare` (SI et lignes) et `PackingListJsonWriter` sont gardés pour le futur stockage dans `api-extranet`. Tant qu'il n'existe pas, le QR code pointe vers une adresse qui ne reçoit plus les nouvelles packing lists.

### Routes ajoutées aux proxies

| Proxy | Route | Source M3 / IDM | Réponse |
|---|---|---|---|
| `api-proxy-m3` | `GET /api/v1/customer-orders/{co}` | OIS100MI GetHead (service interne existant) | `orderNumber`, `customerNumber`, `customerReference` (CUOR), `orderType` (ORTP), `status`, `orderDate`, `requestedDeliveryDate` |
| `api-proxy-m3` | `GET /api/v1/customer-orders?query=` | OIS100MI SearchHead (service interne existant) | résumés comme `/customers/{cuno}/customer-orders` |
| `api-proxy-m3` | ajout de `orderType` et `customerReference` à `GET /api/v1/customers/{cuno}/customer-orders` | OIS100MI LstHead | champs ajoutés (compatible) |
| `api-proxy-m3` | `GET /api/v1/customer-orders/{co}/lines` | OIS100MI LstLine (+ DLQT, ALUN, ITDS) ; ETA CUGEX1 `F1DAT3` par CUSEXTMI (fichier configurable `customer-order-lines.eta-file`, défaut OOLINE ; clés PK à valider) | `lineNumber`, `lineSuffix`, `itemNumber`, `itemName`, `orderedQuantity`, `deliveredQuantity`, `unit`, `status`, `estimatedArrivalDate` |
| `api-proxy-m3` | `GET /api/v1/customer-orders/{co}/stock-transactions?transactionType=` | MWS070MI LstTransByOrder (service interne existant) | `lotNumber`, `itemNumber`, `quantity` (TRQT), `deliveryNumber` (RIDI), `transactionType` |
| `api-proxy-m3` | `GET /api/v1/customer-orders/{co}/genealogy` | récursion de `/customer-orders/{co}/lots` (MO, TTYP 31 puis 11) en conservant le parent | arbre `lotNumber`, `itemNumber`, `manufacturingOrder`, fournisseur, `children` |
| `api-proxy-m3` | `GET /api/v1/items/{itemNumber}/alternate-units` | MMS015MI Lst | `unitCode` (ALUN), `conversionFactor` (COFA) |
| `api-proxy-m3` | ajout de `netWeight`, `grossWeight` et `volume` à `GET /api/deliveries/{dlix}` | MWS410MI GetHead (`NEWE`, `GRWE`, `VOL3` ; à confirmer sur M3) | champs ajoutés (compatible), `BigDecimal`, `null` si absents |
| `api-proxy-m3` | type de conteneur dans `GET /api/shipments/{id}` | DRS100MI (champ à vérifier ; TRCA supposé) | `containerType` ajouté |
| `api-proxy-ion` | `GET /api/v1/idm/items?query=&limit=` | IDM `/items/search` (client interne `IInforDocumentManagementApi`) | `IdmItemDTO[]` : `id` (pid), `entityType`, `resourceName`, `mimeType`, `attributes`, `lastChangedAt` |
| `api-proxy-ion` | `GET /api/v1/idm/items/{pid}` | IDM item | `IdmItemDTO` |
| `api-proxy-ion` | `GET /api/v1/idm/items/{pid}/resource` | IDM `items/{pid}/resource/stream` | flux binaire |

### Codes d'erreur

Clés `error.<code>` dans `messages_fr.properties` et `messages_en.properties`. Liste : `config/ErrorCodes.java`, plus les littéraux `language.unsupported` et `user.id.missing` (400).

| Code | HTTP |
|---|---|
| `document-category.not-found` | 404 (catégorie), 400 (type avec `categoryId` inconnu) |
| `document-category.code-exists` | 409 |
| `document-type.not-found` | 404 |
| `document-type.code-exists` | 409 |
| `document-type.invalid-search-criterion` | 400 |
| `document-type.unknown` | 400 |
| `order-status.invalid-code` | 400 |
| `order-status.invalid-labels` | 400 |
| `order-type.invalid-code` | 400 |
| `setting.not-found` | 404 |
| `setting.invalid-value` | 400 |
| `packing-list-item-unit.invalid` | 400 |
| `order.not-found` | 404 |
| `orders.search-criteria-required` | 400 |
| `orders.invalid-criterion` | 400 |
| `m3.unavailable` | 502 |
| `idm.unavailable` | 502 |
| `ion.unavailable` | 502 |
| `graph.unavailable` | 502 |
| `document.not-found` | 404 |
| `documents.empty-selection` | 400 |
| `documents.selection-too-large` | 400 |
| `bundle.not-found` | 404 |
| `bundle.expired` | 410 |
| `bundle.revoked` | 410 |
| `bundle.empty-selection` | 400 |
| `bundle.expiry-invalid` | 400 |
| `bundle.document-not-visible` | 400 |
| `customer.not-found` | 400 |
| `customer-user.not-found` | 404 |
| `customer-user.already-exists` | 409 |
| `packing-list.si-missing` | 400 |
| `packing-list.si-invalid` | 400 |
| `packing-list.not-wfp-customer` | 400 |
| `packing-list.no-delivery` | 409 |
| `packing-list.delivery-data-missing` | 409 |
| `language.unsupported` | 400 |
| `user.id.missing` | 400 |

`wfp.unavailable` (502) : supprimé le 2026-12-11 avec la publication vers `api-wfp` (la SPA le traite encore comme une indisponibilité amont, code sans effet).

## SPA (conception)

Conception du 2026-12-07, non implémentée. Le contrat d'API ci-dessus fait foi ; cette section ne décrit que la SPA. Les points « Qn » attendent une décision (fin de section).

### Socle et structure

- Squelette `npm create @nutriset/react-spa` (via `New-ApiSpaRepositories.ps1`), aligné sur `spa-controle-gestion-react` : React 19, TypeScript strict, Vite, Fluent UI 9, `react-router-dom` 7, Vitest et Testing Library, oxlint. `@nutriset/react` ^1.6.0 (installé depuis un tarball local tant que la 1.6.0 n'est pas publiée). État React natif seulement, sans bibliothèque de cache.
- Repris du socle, sans réécriture : `initCore`, `useAuthBootstrap`, `SocleProvider`, `AuthorizationProvider` (`loadCurrentUser` = `GET /api/v1/me`, type `ExtranetUser extends CurrentUser` avec `language`, `userType`, `customerNumbers`, lu par `useCurrentUser`), `RequirePermission`, `useCan`, `filterNavSections`, `AppLayout` (sélecteur FR/EN dans `topbarActions` ; avatar = `GET /api/v1/me/photo`, initiales de `displayName` en repli), `RestClient` et décorateurs, `@FileResponse`, `saveBlob`, `HttpError`, i18n (`initI18n`, `useTranslate`, `changeLanguage`, `useFormat`), `DataTable`, `FeedbackProvider` (toasts, confirmations).
- Les droits se lisent en permissions seulement ; `userType` ne sert qu'à l'affichage.

```
src/
  App.tsx        deux arbres : /share (public) et application authentifiée
  routes.tsx     table route → page → permission (testée)
  menu.tsx       sections Commandes, Partage, Administration ; permission par entrée
  engine/        errors.ts (HttpError → erreur d'interface), download.ts, useApiResource.ts, language.ts
  i18n/          fr.ts, en.ts (common, orders, order, documents, bundles, share, admin, users, errors)
  layout/        MainLayout.tsx (AppLayout, LanguageMenu), PublicLayout.tsx
  model/         *.model.ts (DTO du contrat), permissions.ts (type Permission), bundleCart.ts (réducteur pur)
  service/       ApiExtranet.ts (@RequestMapping('/api/v1')), BusinessService.ts, MockApiExtranet.ts, ServiceContext.tsx
  components/    ErrorState, UpstreamUnavailable, EmptyState, CopyLinkField, ExternalLink, LanguageMenu
  pages/         orders/, order/, bundles/, share/, admin/, customer-users/
  test/          setup.ts, renderWithProviders.tsx (profils de permissions)
```

- `useApiResource(loader, deps)` : `{ data, loading, error, reload }`, relancé quand la langue change, résultat ignoré après démontage.
- Mock : reproduit les règles de l'API (commande hors périmètre → 404, interne sans client ni texte → 400, `bundle.revoked` testé avant `bundle.expired`, documents masqués absents pour un client) ; profils `internal`, `admin` et `customer` choisis par une constante du mock.

### Écrans et routes

Toute route authentifiée est dans `RequirePermission` et son entrée de menu porte la même permission ; l'API reste l'autorité. Chemins d'API relatifs à `/api/v1`.

| Route | Écran | Permission | Permission en plus dans l'écran | Endpoints |
|---|---|---|---|---|
| `/` | redirection vers `/orders` | | | |
| `/orders` | recherche de commandes | `orders:read` | choix du client : `customers:all:read` | `GET /orders`, `GET /customers` |
| `/orders/:orderNumber` | fiche commande (onglets ci-dessous) | `orders:read` | par onglet | `GET /orders/{n}`, `/lines`, `/lots`, `/documents`, `/genealogy`, `/m3-links` ; `.../content`, `POST .../archive`, `PUT`/`DELETE /documents/{id}/visibility`, `POST .../packing-list` |
| `/bundles` | liasses (filtres `mine`, `includeInactive`) | `bundles:share` | | `GET /bundles`, `DELETE /bundles/{id}` |
| `/bundles/new` | création depuis le panier | `bundles:share` | | `POST /bundles` |
| `/bundles/:id` | détail, copie du lien, révocation | `bundles:share` | | `GET /bundles/{id}`, `DELETE /bundles/{id}` |
| `/admin/document-categories` | catégories | `document-types:write` | | `GET`, `POST`, `PUT /document-categories` |
| `/admin/document-types` | types IDM, visibilité par défaut | `document-types:write` | | `GET`, `POST`, `PUT /document-types`, `GET /document-categories` |
| `/admin/order-statuses` | statuts affichés, libellés | `settings:write` | | `GET`, `PUT`, `DELETE /order-statuses` |
| `/admin/order-types` | types de commande | `settings:write` | | `GET`, `PUT`, `DELETE /order-types` |
| `/admin/settings` | paramètres métier | `settings:write` | | `GET`, `PUT /settings` |
| `/admin/packing-list-units` | unités d'articles | `settings:write` | | `GET`, `PUT`, `DELETE /packing-list/item-units` |
| `/admin/customer-users` | utilisateurs clients | `customer-users:write` | recherche client : `customers:all:read` | `GET`, `POST`, `PUT /customer-users`, `GET /customers` |
| `/share?token=` | liasse publique | aucune (sans MSAL ni `/me`) | | `GET /public/bundles/{token}`, `.../documents/{id}/content`, `.../archive` |
| `*` | page introuvable | | | |

Fiche commande : chaque onglet se charge à sa première ouverture, ses erreurs restent locales (une panne IDM n'empêche pas de voir les lignes).

| Onglet ou action | Permission | Contenu |
|---|---|---|
| Synthèse | `orders:read` | en-tête, client, pays, factures (numéro, échéance ; pas de date de facture) ; lien M3 de la commande si `m3-links:read` |
| Lignes et livraisons | `orders:read` | article, quantités commandée et livrée, unité, statut, ETA |
| Lots | `orders:read` | lot, article, quantité, livraison, péremption ; liens M3 lot et article si `m3-links:read` |
| Documents | `documents:read` | groupés par catégorie dans l'ordre de l'API ; téléchargement unitaire ; sélection et ZIP |
| Visibilité d'un document | `documents:visibility:write` | état (`visibleToCustomer`, source `TYPE` ou `EXCEPTION`) ; forcer visible ou masqué (`PUT`) ; revenir au type (`DELETE`) |
| Ajout au panier de liasse | `bundles:share` | refusé pour un document masqué aux clients (`visibleToCustomer = false`) |
| Généalogie | `genealogy:read` | arbre Fluent `Tree` depuis les lots livrés ; OF, fournisseur, lot fournisseur ; `m3Url` |
| Packing list WFP | `packing-list:generate` | confirmation, Excel téléchargé ; 502 traité comme une indisponibilité amont |

### Parcours

- **Recherche de commandes :** critères dans l'URL (`/orders?customerNumber=&criterion=&q=`) pour le retour arrière et le lien direct ; dernier résultat gardé en contexte (retour depuis la fiche sans rappel), invalidé au changement de langue. Interne : client facultatif (combobox, `GET /customers?query=` dès 2 caractères, délai 300 ms), critère (`ALL` par défaut, `ORDER_NUMBER`, `CUSTOMER_REFERENCE`, `INVOICE_NUMBER`), texte ; envoi bloqué sans client ni texte (règle du 400 `orders.search-criteria-required`). Client : son périmètre se charge à l'ouverture, filtre facultatif sur `me.customerNumbers` s'il en a plusieurs, critère et texte facultatifs ; `customerNumbers` vide → état « aucun client rattaché », sans appel. Résultats dans `DataTable` (numéro, référence client, client, type, statut, date de commande, date de livraison demandée), tri et filtre locaux ; clic → fiche.
- **Fiche :** 404 `order.not-found` → état « commande introuvable », même texte qu'une commande hors périmètre.
- **Téléchargements authentifiés :** méthodes `@FileResponse`, puis `saveBlob(blob, fileName ?? repli)`. Repli nécessaire tant que `Content-Disposition` n'est pas exposé par CORS : `DocumentDTO.fileName`, `<orderNumber>.zip`, `packing-list-<CUOR sans espaces>.xlsx`. Bouton désactivé avec indicateur pendant l'appel ; contenu en mémoire (ZIP limité à `extranet.documents.archive-max-count`, 100).
- **Visibilité :** après `PUT`, la ligne est mise à jour depuis `DocumentVisibilityDTO` ; après `DELETE`, la liste des documents est rechargée.
- **Liasses :** panier `bundleCart` (clé `orderNumber` + `documentId`, plusieurs commandes possibles, `sessionStorage`) alimenté depuis l'onglet Documents. Création : libellé, expiration facultative (sinon défaut de l'API, voir E2), destinataire facultatif présenté comme mémo (aucun e-mail envoyé). 201 → détail avec `CopyLinkField` (`navigator.clipboard`, repli par sélection du texte) et panier vidé. Liste : créateur, expiration, état (active, expirée, révoquée). Révocation avec confirmation (idempotente). Erreurs `bundle.*` et `documents.selection-too-large` dans le formulaire.
- **Liasse publique `/share` :** arbre monté hors `AuthorizationProvider`, amorçage MSAL sans connexion automatique ni validation de session (`autoLogin` et `validateSessionOnStartup` à `false`), `RestClient` dont `getToken` renvoie `null`. Documents par catégorie, téléchargement unitaire et ZIP (repli : `PublicBundleDocumentDTO.fileName`, `<libellé>.zip`). États : jeton absent ou 404 `bundle.not-found` → lien invalide ; 410 `bundle.revoked` → lien révoqué ; 410 `bundle.expired` → lien expiré ; liste vide → aucun document disponible. Langue du navigateur et sélecteur local, sans `PUT`. Aucune ressource tierce sur la page, jeton jamais journalisé.
- **Packing list :** dialogue de confirmation, `POST`, enregistrement de l'Excel ; 502 `wfp.unavailable` affiché comme une indisponibilité amont avec « Réessayer » (aucun Excel). Le nom du fichier vient de `Content-Disposition` (exposé par `ExposeContentDispositionWebFilter` d'`api-extranet`), repli `packing-list-<CUOR sans espaces>.xlsx`. Erreurs `packing-list.*` affichées telles quelles (bouton visible pour toute commande, voir E4).
- **Administration :** `DataTable` et dialogue de saisie ; libellés FR et EN saisis tous deux ; chaque `PUT` renseigne tous les champs (remplacement) ; suppression avec confirmation ; liste rechargée après chaque écriture ; 400 et 409 dans le dialogue. Paramètres : saisie selon `valueType` (entier, décimal, texte, case à cocher) avec unité et description ; contrôle local indicatif, le 400 `setting.invalid-value` fait foi. Types : catégorie choisie dans la liste, critère `ORDER`, `BATCH` ou `INVOICE`.
- **Utilisateurs clients :** liste filtrable par client ; création (e-mail, nom, CUNO choisis par recherche client), l'invitation B2B est envoyée par Microsoft (`send-invitation-message`), pas par l'extranet ; 502 `graph.unavailable` → relance proposée ; modification (nom, actif, CUNO, tous envoyés) ; désactivation avec confirmation rappelant qu'elle ne retire pas l'utilisateur du groupe Entra.
- **Langue :** `initI18n` avec la langue du navigateur (`fr*` → `fr`, sinon `en`), puis `me.language` s'il est renseigné. Le sélecteur appelle `changeLanguage` puis `PUT /api/v1/me/preferences` ; en cas d'échec, toast et langue locale gardée. `Accept-Language` suit la langue du socle ; les données à libellés se rechargent.

### Erreurs, états, accessibilité

`engine/errors.ts` (fonction pure) convertit un `HttpError` en `{ status, code, message }`. Le texte affiché est le `message` de l'API, déjà traduit depuis `error.<code>` selon `Accept-Language` : la SPA ne recopie pas le catalogue ; elle n'a que des textes de repli (`errors.network`, `errors.generic`) et les titres de ses états. Le `code` pilote le comportement :

| Cas | Comportement |
|---|---|
| 400, 409 | message dans le formulaire ou le dialogue |
| 401 | renouvellement du jeton par le socle ; si l'échec persiste, message et reconnexion |
| 403 | `AccessDenied` du socle |
| 404 `order.not-found`, `bundle.not-found` | état « introuvable » de la page |
| 404 `document.not-found` | toast et rechargement des documents |
| 410 `bundle.revoked`, `bundle.expired` | états dédiés de `/share` |
| 502 `m3.unavailable`, `idm.unavailable`, `ion.unavailable`, `graph.unavailable` | `UpstreamUnavailable` limité à la section, bouton « Réessayer » |
| réseau, corps non JSON | `errors.network`, `errors.generic` |

- Chaque chargement a un indicateur étiqueté, un état vide explicite et l'erreur ci-dessus ; aucune décision de droit avant `ready`.
- Accessibilité (WCAG 2.1 AA visé) : composants Fluent, `aria-label` sur chaque tableau, champs étiquetés, visibilité indiquée par texte et icône, confirmation des actions destructrices et de la publication, focus sur le titre d'un état d'erreur de page, `lang` mis à jour par le socle, liens M3 en nouvel onglet signalés et rendus seulement en `https:`.
- Sécurité : ni `dangerouslySetInnerHTML`, ni décodage de jeton ou de rôle, ni secret.

### Configuration et déploiement

- `.env.local` : `VITE_API_URL=http://localhost:7028` ; `.env.test` et `.env.production` : URL d'`api-extranet` (`<A_RENSEIGNER>`, hôte créé par Terraform). Le reste vient de `GET /frontend-config` (`frontend-config.app-name: spa-extranet` ; fichiers générés par Terraform dans `configuration/spring-config/spa/generated/spa-extranet/`).
- L'URL de la SPA renseigne `extranet.bundles.share-base-url` (la SPA attend `/share?token=`) et `extranet.customer-users.invite-redirect-url`.
- Pipelines `react-spa` copiés de `spa-controle-gestion-react` ; les routes profondes (`/orders/...`, `/share`) doivent servir `index.html` (à vérifier sur l'hébergement).

### Tests attendus

`npx tsc -b`, `npx vitest run` et `npx oxlint src` verts. Au minimum : chaque route authentifiée de `routes.tsx` a sa permission ; menu filtré pour les trois profils ; onglets et actions de la fiche selon les permissions ; chaque ligne du tableau d'erreurs ; réducteur du panier ; recherche (interne sans client ni texte, client sans CUNO) ; noms de repli et 502 `wfp.unavailable` de packing list ; `/share` (quatre états, aucun appel `/me`, aucun en-tête `Authorization`) ; langue (préférence au démarrage, `PUT`, échec) ; corps complets des `PUT` d'administration.

### Lots d'implémentation

État au 2026-12-07 : lots 0a à 9 faits (non commités ; documentation de la SPA dans `README.md` et `docs/`). Préalable utilisateur : publier `@nutriset/react` 1.6.0 (la SPA l'installe d'un tarball local, `file:` dans `package.json`, à remplacer par `^1.6.0` puis régénérer le lock). Chaque lot finit par `tsc`, `vitest` et `oxlint` verts.

| Lot | Modèle | Périmètre | Fichiers principaux | Acceptation |
|---|---|---|---|---|
| 0a | Sonnet | fait : `@nutriset/react` 1.6.0 (en-têtes de réponse de `@FileResponse`, `code` d'un `HttpError`, sélection de lignes de `DataTable`) | `packages/react/src/core/rest/`, `.../table/`, `docs/core.md`, `docs/table.md` | tests du socle verts ; publication par l'utilisateur |
| 0b | Sonnet | fait, remplacé : filtre `ExposeContentDispositionWebFilter` dans `api-extranet` (origines laissées au CORS d'App Service), 502 `wfp.unavailable`, `GET /bundles/settings` | `api-extranet` | test : `Access-Control-Expose-Headers` contient `Content-Disposition` |
| 1 | Sonnet | squelette : deux arbres, routes et menu, `engine/`, i18n, tous les modèles, `ApiExtranet`, `BusinessService`, mock, layout et langue | `App.tsx`, `routes.tsx`, `menu.tsx`, `engine/*`, `i18n/*`, `model/*`, `service/*`, `layout/*` | tests routes, menu, `errors.ts`, langue ; mock navigable avec les trois profils |
| 2 | Sonnet | recherche et fiche : synthèse, lignes, lots, liens M3 | `pages/orders/*`, `pages/order/*` | tests interne et client, 404, 502 par onglet |
| 3 | Sonnet | documents : liste, téléchargement, ZIP, visibilité, packing list | `pages/order/DocumentsTab*`, `PackingListButton*`, `engine/download.ts` | tests sélection, ZIP, repli de nom, visibilité, avertissement |
| 4 | Sonnet | généalogie | `pages/order/GenealogyTab*` | arbre rendu, clavier, liens `https:` seulement |
| 5 | Sonnet | liasses : panier, création, liste, détail, révocation, copie | `model/bundleCart.ts`, `pages/bundles/*` | réducteur, erreurs `bundle.*`, document masqué refusé |
| 6 | Sonnet | page publique `/share` | `pages/share/*`, `layout/PublicLayout.tsx` | quatre états, sans `/me` ni `Authorization` |
| 7 | Sonnet | administration des référentiels | `pages/admin/*` | corps complets, 409, confirmation de suppression |
| 8 | Sonnet | utilisateurs clients | `pages/customer-users/*` | création, 409, 502 avec relance, modification complète |
| 9 | Haiku | fait : `README.md`, `docs/README.md`, `docs/architecture.md`, `docs/api.md`, `docs/domaine.md`, `docs/securite-roles.md`, `docs/fonctionnalites/` (commandes, fiche-commande, documents, liasses, partage-public, packing-list, administration, utilisateurs-clients, langue) | `docs/` | permissions identiques à ce contrat |

### Parité avec l'ancien site

Non repris, par décision : connexion par mot de passe (Entra ID, invités B2B), mot de passe du lien de téléchargement (jeton signé à expiration), envoi d'e-mail (lien copié), regroupement par facture et ordre INI dans le ZIP (FCR document ordinaire), rôle et société saisis sur l'utilisateur (rôle par groupe Entra, périmètre par CUNO), page de paramétrage INI (écrans d'administration). Écart restant : drapeau pays et société dans la liste des commandes (E3).

### Écarts API constatés

- **E1 (résolu le 2026-12-07) :** le CORS d'App Service (`enable_cors` du module Terraform `linux-webapp`, origines `*.app.nutriset.fr` et `*.app-test.nutriset.fr`) ne peut pas exposer d'en-têtes. `api-extranet` ajoute `Access-Control-Expose-Headers: Content-Disposition` par `ExposeContentDispositionWebFilter` ; l'en-tête d'avertissement de packing list est supprimé (502 `wfp.unavailable`). `enable_cors` est activé dans la PR d'infrastructure (API seulement, pas `api-wfp`).
- **E2 :** les bornes d'expiration d'une liasse (`BUNDLE_VALIDITY_DAYS_DEFAULT`, `BUNDLE_VALIDITY_DAYS_MAX`) ne sont lisibles que par `GET /settings` (`settings:write`) : un interne non administrateur choisit une date sans connaître le plafond et reçoit `bundle.expiry-invalid`. Résolu : `GET /api/v1/bundles/settings`.
- **E3 (facultatif) :** `OrderSummaryDTO` n'a ni `customerName` ni `destinationCountry` (affichés par l'ancienne liste).
- **E4 (facultatif) :** aucun indicateur client WFP sur `OrderDTO` : le bouton de packing list s'affiche pour toute commande et l'API répond 400 `packing-list.not-wfp-customer`.
- **E5 (information) :** le gabarit du socle appelle `/api/me` ; la SPA appelle `/api/v1/me`. Le workspace `extranet.code-workspace` contient encore `api-mail` alors qu'aucun e-mail n'est envoyé.

### Décisions (SPA, 2026-12-07)

Q1 : socle npm 1.6.0 (`@FileResponse({ withHeaders })`, `HttpError.code`, sélection de `DataTable`). Q2 : CORS d'origines par App Service (API seulement), `Content-Disposition` exposé par un filtre d'`api-extranet`, jamais d'erreur par en-tête (packing list : 502 `wfp.unavailable`). Q3 : `GET /api/v1/bundles/settings`. Q4 : permissions validées telles quelles. Q5 : WAF `PartoutSaufOT` pour `api-extranet` et `spa-extranet` (décision révisée, remplace `InterneSaufOT`), routes publiques comprises. Q6 : dépôts créés par `New-ApiSpaRepositories.ps1`. Texte d'origine des questions conservé ci-dessous.

#### Questions d'origine

- **Q1, socle npm :** (a) en-têtes de réponse dans le retour de `@FileResponse` (indispensable pour `X-Packing-List-Warning`), (b) lecture typée du `code` d'un `HttpError`, (c) sélection de lignes dans `DataTable`. Options : socle 1.6.0 (compatible) ou contournement dans la SPA (`fetch` direct, `DataGrid` Fluent en `multiselect`). Recommandation : socle 1.6.0, lot 0a.
- **Q2, CORS :** (A) CORS dans le socle Maven avec en-têtes exposés configurables et `enable_cors = false` pour `api-extranet` ; (B) garder le CORS d'App Service et changer le contrat de packing list (nouvel endpoint renvoyant l'état de publication) ; (C) renoncer à l'avertissement dans la SPA. Recommandation : A.
- **Q3, bornes de liasse :** (A) `GET /api/v1/bundles/settings` (`bundles:share`) renvoyant `defaultValidityDays` et `maxValidityDays` ; (B) date libre, le 400 fait foi. Recommandation : A (ajout compatible, permission existante).
- **Q4, permissions :** la SPA n'introduit aucune permission ; valider le tableau « Écrans et routes » (réutilisation des permissions existantes, y compris `customers:all:read` pour le choix du client). Recommandation : valider tel quel.
- **Q5, exposition :** les clients sont externes ; avec le WAF en `InterneSaufOT`, ni la SPA ni l'API ne leur sont accessibles, pas seulement `/share`. Options : `PartoutSaufOT` pour `spa-extranet` et `api-extranet` (authentification Entra, routes publiques comprises, limitation de débit en amont) ou `InterneSaufOT` jusqu'à nouvel ordre (clients bloqués). Recommandation : `PartoutSaufOT` à la mise en service.
- **Q6, création des dépôts :** `api-extranet` est local et sans dépôt git ; `New-ApiSpaRepositories.ps1 -Name extranet` crée les deux dépôts, un squelette d'API et l'infrastructure (`-Only Spa` exige l'API déjà dans `azure-infrastructure`). Options : script complet puis remplacement du squelette d'API par le code local dans la PR d'initialisation ; ou dépôt d'API et Terraform créés à la main puis `-Only Spa`. Recommandation : script complet, essai à blanc d'abord.

## Reprise des données HFSQL (phase 7)

Conception arrêtée le 2026-12-04 ; script : `api-extranet/scripts/Import-HfsqlReferenceData.ps1` (hors Flyway, idempotent, rejouable par environnement). Mode d'emploi utilisateur (export WinDev, exécution, contrôles) : `api-extranet/docs/reprise-hfsql.md`. Hors périmètre : `Utilisateur`, `Telechargement`, `FichierTelechargement`, `GroupeTelechargement`, `Societe`, `DateFCRCommande`.

**Source.** Rubriques lues dans `ExtranetV2_WebService.xdd` (génération 38, 2020) et confirmées par les classes de mapping `M*.wdc` (2022). `CategorieDocument.M3Categorie` existe dans `MCategorieDocument.wdc` mais pas dans le `.xdd` : l'analyse a évolué après 2020 (`.wdd` 2022 binaire, non lisible) ; non reprise. Aucun booléen ni date dans le périmètre.

| Table HFSQL | Rubriques (type) | CSV attendu (en-tête exact) |
|---|---|---|
| `CategorieDocument` | `IdCategorieDocument` (id auto 8 o), `ExtranetCategorieFR` (texte 100), `ExtranetCategorieEN` (texte 50), `M3Categorie` (texte, non reprise) | `CategorieDocument.csv` : `IdCategorieDocument;ExtranetCategorieFR;ExtranetCategorieEN` |
| `TypeDocumentM3` | `IdTypeDocumentM3` (id auto), `LibelleTypeDocumentM3` (texte 100 = entité IDM), `IdCategorieDocument` (entier 8 o, liaison) | `TypeDocumentM3.csv` : `IdTypeDocumentM3;LibelleTypeDocumentM3;IdCategorieDocument` |
| `StatutCommandes` | `IdStatut` (id auto), `oaorstM3` (entier 4 o, défaut 0) | `StatutCommandes.csv` : `IdStatut;oaorstM3` |
| `Parametrage` | `IdParamete` (id auto), `CleParametre` (texte 200), `ValeurParametre` (texte 1001) | `Parametrage.csv` : `IdParamete;CleParametre;ValeurParametre` |
| `DocumentVisible` | `IDDocument` (id auto), `idIdm` (texte 100 = pid IDM), `IdUtilisateur` (non repris) | `DocumentVisible.csv` : `IDDocument;idIdm` |
| (contrôle) | `HNbEnr` de chaque fichier | `Comptages.csv` : `Fichier;NbEnr` |

Format : UTF-8 (BOM toléré), séparateur `;`, première ligne = en-tête, valeurs entre guillemets doubles (guillemet interne doublé), fin de ligne CRLF ; colonnes en plus ignorées et signalées, colonne manquante = fichier rejeté.

**Mapping.** Marqueur d'auteur : `updated_by = 'hfsql-migration'`. Une ligne dont `updated_by` n'est ni `NULL` ni ce marqueur a été modifiée par un administrateur : le script ne la touche plus (statut « conservée »).

- **`document_category`** : `code` = `ExtranetCategorieEN` (FR si vide) sans accents, en majuscules, `[^A-Z0-9]+` → `_`, `_` de bord retirés, 50 caractères max ; vide → `CAT_<Id>` ; collision → `<code>_<Id>`. `label_fr`/`label_en` = libellés tronqués ; un seul renseigné → recopié dans l'autre (avertissement) ; aucun → rejet. `sort_order` = rang par `IdCategorieDocument` × 10 et `active = true` (à l'insertion seulement). Clé d'upsert : `code` ; mise à jour des libellés.
- **`document_type`** : `code` = `LibelleTypeDocumentM3` sans espaces de bord, doit respecter `^[A-Za-z][A-Za-z0-9_]{0,99}$` (sinon rejet). `category_id` = catégorie reprise de `IdCategorieDocument` ; absente, 0 ou rejetée → `NULL` et `active = false` (l'ancien site ne cherchait que les types d'une catégorie). Libellés FR et EN = `code` (aucun libellé de type dans HFSQL, à revoir). Recherche, comparaison exacte du code : `M3_CustomerInvoice` → `INVOICE`, `M3_InvoiceNumber` ; `M3_Quality` → `BATCH`, `M3_BatchNumber` ; `External_analysis_report` → `BATCH`, `M3_BatchNumber`, `resource_name_pattern = '%PDF'` ; tout autre → `ORDER`, `M3_OrderNumber` (`DocumentM3Business.wdc` du Référentiel). `visible_to_customer = false` (comme l'ancien site : un document n'était visible que s'il figurait dans `DocumentVisible`), `sort_order` = rang par `IdTypeDocumentM3` dans la catégorie × 10 (insertion seulement). Doublon de code : le plus petit `IdTypeDocumentM3` gagne, les autres rejetés. Clé d'upsert : `code` ; mise à jour de `category_id`, `search_*`, `active`.
- **`order_status.displayed`** : `code` = `oaorstM3` sur deux chiffres ; hors 1..99 (dont la valeur par défaut 0) → rejet. Statut absent de la table → inséré avec libellés `NULL` (résolution par seuil). Synchronisation : `displayed = true` pour les codes du CSV, `false` pour les autres (sauf lignes conservées). Le 77 est chargé mais l'API applique sa règle propre (information dans le rapport).
- **`business_setting` `DELAIS_RECOUVREMENT`** : ligne `UPPER(TRIM(CleParametre)) = 'DELAIS_RECOUVREMENT'` de plus petit `IdParamete` (doublons signalés) ; valeur `^[0-9]+$` (entier Java) sinon rejet et valeur inchangée. `UPDATE` seul (la ligne vient de V3). Autres clés : ignorées, rapport par nom de clé sans la valeur.
- **`document_visibility_exception`** : `document_id` = `idIdm` sans espaces de bord, conforme au pid accepté par l'API (`[A-Za-z0-9_][A-Za-z0-9._~-]{0,199}`) sinon rejet ; `document_type_code` = préfixe du pid avant le premier `-` (le pid IDM commence par l'entité, cf. `DocumentBusiness.wdc`), absent ou non conforme → rejet (identifiants Origyn probables). `visible = true`, `updated_at = NOW()` (pas de date dans HFSQL). Type inconnu ou inactif : chargé avec avertissement (sans effet tant que le type n'est pas actif). Doublon insensible à la casse (comparaison de l'ancien système) : le plus petit `IDDocument` gagne. `INSERT ... ON CONFLICT (document_id) DO NOTHING` ; les lignes `hfsql-migration` absentes du CSV sont supprimées (document re-masqué dans l'ancien site entre deux passages).

**Exécution.** Ordre : catégories, types, statuts, paramètre, exceptions, dans une seule transaction (erreur SQL = tout annulé). Les six CSV (dont `Comptages.csv`) sont obligatoires : un fichier manquant, un en-tête incomplet ou un fichier non UTF-8 arrêtent le script avant toute écriture ; un fichier sans ligne aussi, sauf `-AllowEmpty` ; un nombre de lignes différent de `Comptages.csv` aussi. `-DryRun` exécute puis annule et produit le rapport. Aucune valeur de CSV n'est concaténée dans du SQL (données nettoyées puis chargées par `\copy` dans des tables temporaires). Mot de passe : `$env:PGPASSWORD` (jeton Entra sur Azure), jamais en paramètre ; CSV et rapports hors dépôt. Codes de sortie : 0 sans rejet, 2 terminé avec rejets ou avertissements à relire, 1 erreur fatale (rien écrit).

**Rapport** (dans `-ReportDirectory`, défaut = dossier des CSV) : `reprise-hfsql-<base>-<horodatage>-synthese.csv` (`Table;Lus;Inseres;MisAJour;Inchanges;Conserves;Ignores;Rejetes;Supprimes;NbEnrSource`) et `...-details.csv` (`Table;Cle;Statut;Motif`). Pour chaque table : `Lus = Inseres + MisAJour + Inchanges + Conserves + Ignores + Rejetes` et `Lus = NbEnr` de `Comptages.csv`. Statuts de détail : `Rejete`, `Ignore`, `Conserve`, `Avertissement`, `Supprime`, `Info` ; seuls `Rejete` et `Avertissement` donnent le code 2. Un doublon (type, statut, `DELAIS_RECOUVREMENT`, exception) est rejeté ; un type sans catégorie valide donne un avertissement.

**Acceptation.** Comptages cohérents ; les trois types spéciaux présents avec leurs critères ; `DELAIS_RECOUVREMENT` non `NULL` ; au moins un statut affiché ; un second passage sur les mêmes CSV ne modifie rien ; `-DryRun` ne modifie rien. Relecture humaine avant mise en service : libellés FR/EN des types (= code) et des catégories, codes de catégorie, `visible_to_customer` par type (tous `false`), statuts affichés, valeur de `DELAIS_RECOUVREMENT`, types inactifs faute de catégorie, exceptions sur type inconnu, contrôle de quelques pid dans IDM (`GET /api/v1/idm/items/{pid}` d'`api-proxy-ion`). Dernier passage à la bascule ; ne plus rejouer ensuite (une exception supprimée par l'API serait recréée).

**À valider.** Pid IDM liés à une version (une nouvelle version change le pid et perd l'exception, comme dans l'ancien système) ; l'ancien système comparait les pid sans casse, l'API les compare exactement ; serveur et base HFSQL de production (l'analyse cite `EXTRANET_V2_TEST` sur `SRV45:4900` et `192.168.18.25:4900`) ; droits DML du compte qui exécute le script sur Azure (membre de `extranet-user`).

## Points sensibles

- **URL des QR codes :** les QR codes imprimés pointent vers `https://wfp.api.nutriset.fr/api/packing-lists/{SI}` (route existante sans version d'`api-wfp`). Cette route ne doit jamais changer ni être dépréciée.
- **Bascule :** l'ancien extranet appelle les routes Extranet du webservice Référentiel ; elles restent en place jusqu'au retrait de l'ancien site.
- **Doublons de lignes livrées :** la jointure ancienne OOLINE/ODLINE/CUGEX1 sans filtre de fichier dupliquait des lignes ; filtrer `CUGEX1` par fichier.
- **Routes publiques des liasses :** `/share` (SPA) et `/api/v1/public/**` (API) sont les seules routes sans authentification ; le WAF de `api-extranet` et `spa-extranet` est en `PartoutSaufOT` (décision révisée, remplace celle du 2026-12-04), elles sont donc ouvertes à Internet. Le jeton figure dans l'URL : `PublicTokenMaskingWebFilter` le masque dans le journal de requêtes du socle. Limites : au niveau DEBUG, Spring écrit le chemin brut et `BundleDTO.url` contient le jeton ; garder `org.springframework` en INFO ou plus. Pas de limitation de débit (à poser en amont).
- **Contrôle d'accès aux documents :** un document n'est jamais servi sur son seul pid ; l'API vérifie qu'il appartient à la commande demandée (ou à la liasse) et qu'il est visible.
- **Secrets de l'ancien système :** identifiants M3, IDM, SMTP, ODBC et ceux de `plp.cfg` (PackingListPAM) sont en clair dans les sources ; à révoquer, jamais à reprendre.

## Reste à faire avant mise en service

- **Infrastructure (PR `azure-infrastructure` #198, branche `20261207-extranet`) :** WAF `PartoutSaufOT` (API et SPA), rôles `ExtranetCustomer`, `ExtranetInternal`, `ExtranetAdmin` et `AllAdmin` sur `api-extranet` (un groupe `GrpSec_Apps_Extranet_<Rôle>_<Env>` par rôle, tous assignés à la SPA), base `extranet-{env}`, permissions Graph `User.Invite.All` et `GroupMember.ReadWrite.All` déclarées sur `api-proxy-msgraph`. Aucune affectation d'identité ni rôle sur les proxies ou `api-wfp` : appels sortants anonymes (décision du 2026-12-11). Après application : `customer-group-id` = identifiant du groupe `GrpSec_Apps_Extranet_ExtranetCustomer_<Env>`, puis `New-ApiSpaRepositories.ps1 -Name extranet -LinkApi`.
- **Actions manuelles :** consentement administrateur des permissions Graph d'`api-proxy-msgraph` ; publication des proxies et des socles (Maven spring 2.16.0 sans `/me`, puis `fr.nutriset.repositories` 1.6.0 avec `entraid-user-profile`, puis parent 2.3.29, puis `api-extranet` et la SPA ; npm 1.6.0) ; reporter le code d'`api-extranet` dans le dépôt cloné et le commiter dans la PR d'initialisation (dossier local verrouillé, code actuel dans `C:\dev\git\staging-extranet\api-extranet`) ; validation sur un vrai M3, IDM et Graph ; reprise des données de référence (phase 7 : script `Import-HfsqlReferenceData.ps1` implémenté et validé sur PostgreSQL local avec des CSV fictifs ; reste l'export, le passage `-DryRun`, le chargement et la relecture par environnement).
- **Configuration :** renseigner les `<A_RENSEIGNER>` de `configuration` : `extranet.bundles.share-base-url` et `extranet.customer-users.invite-redirect-url` (URL de la SPA, 3 environnements), `extranet.customer-users.customer-group-id` (GUID du groupe Entra, 3 environnements), URL des proxies en dev. Vérifier le hostname test d'`api-wfp` (`wfp.api-test.nutriset.fr`, déduit) pour `api.wfp.public-url` (QR code).
- **Stockage des packing lists :** à concevoir dans `api-extranet` (remplace la publication POC vers `api-wfp`), avec une route publique servant l'adresse du QR code.
- **Secrets Key Vault :** `extranet-bundles-signing-key` (32 octets au moins). `api-extranet-entra-id-secret` n'est pas utilisé par `api-extranet` (appels sortants anonymes) : Terraform le référence toujours dans `APP_REGISTRATION_CLIENT_SECRET`, à créer seulement si une autre brique l'exige.
- **Socle et proxies :** `aad-resource-client` inutilisable en WebFlux (principal null) : corriger dans le socle Maven et monter la version ; `GoneException` (410) et `UpstreamUnavailableException` (502) sont locales : à remonter au socle ; `api-proxy-ion` sert le flux binaire via un `IdmStreamResultHandler` local (socle core 2.9.8 sans `DataBuffer`) : recommandé parent >= 2.3.20 et core >= 2.12.0, puis supprimer ce handler.
- **Hypothèses à vérifier sur M3 :** `containerType` = TRCA (DRS100MI) ; ETA des lignes (CUGEX1 `F1DAT3`, clés PK à valider) ; poids NEWE, GRWE et VOL3 (MWS410MI GetHead) ; TTYP 11 pour la généalogie ; fournisseur d'un lot (LotDTO) ; `unit` d'une ligne = ALUN ; signet de commande OIS100.
- **Questions ouvertes :** transaction OIS350MI réellement utilisée par `GET /api/v1/invoices/{invoiceNumber}/customer-orders` (LstInvLines avec `EXIN` en entrée et `ORNO` en sortie supposés, à confirmer sur M3) ; relance d'un `POST /api/v1/customer-users` après 502 non vérifiée contre un vrai annuaire.
