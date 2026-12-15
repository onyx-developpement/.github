<#
.SYNOPSIS
    Cree la base PostgreSQL locale d'une API et les roles pour y acceder.

.DESCRIPTION
    Reproduit en local le schema de droits applique sur Azure par
    azure-infrastructure/scripts/functions/PostgreSQL.ps1 :
      - un role psql-admins (NOLOGIN), proprietaire de la base ;
      - une base <Database>, sans acces pour PUBLIC, dont le proprietaire est psql-admins ;
      - un role groupe <Database>-user (NOLOGIN, ADMIN psql-admins) qui porte les droits sur la base ;
      - le role de connexion <ClientName> (identite applicative), membre du groupe ;
      - un role de connexion par compte de -Members, membre du groupe.

    Le socle Maven azure/postgresql en mode local (spring.r2dbc.azure.postgresql.use-local-server=true)
    se connecte a la base de l'URL R2DBC avec login ET mot de passe egaux a azure.client.name : le role cree ici
    a donc pour mot de passe sa propre valeur (aucun secret n'est stocke dans ce script). Il en va de meme pour
    les roles de -Members (sur Azure ce sont des comptes Entra, sans mot de passe).
    Flyway tourne avec le role <ClientName> et son afterMigrate.sql fait
    REASSIGN OWNED BY <ClientName> TO <Database>-user : le role doit etre membre du groupe.

    Le script est rejouable. Le mot de passe du compte administrateur n'est jamais passe en parametre :
    il est lu dans $env:PGPASSWORD, ou demande par psql.

.PARAMETER ClientName
    Valeur de azure.client.name (identite applicative ; login et mot de passe du role),
    lue dans configuration/spring-config/spring/generated/<app>/application-test.yml.

.PARAMETER Database
    Nom de la base, identique a celui de l'URL R2DBC de la configuration (ex. psqldb-extranet-test).

.PARAMETER Members
    Comptes a ajouter au groupe <Database>-user.

.PARAMETER AdminUser
    Compte PostgreSQL pouvant creer bases et roles (defaut : postgres).

.EXAMPLE
    $env:PGPASSWORD = '<mot-de-passe-admin-postgres>'
    .\New-LocalDatabase.ps1 -ClientName 'id-webapp-nutriset-api-extranet-test-001' -Database 'psqldb-extranet-test' -Members 'prenom.nom@onyx-dev.fr'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$ClientName,

    [Parameter(Mandatory)]
    [ValidatePattern('^psqldb-[a-z0-9-]+$')]
    [string]$Database,

    [string[]]$Members = @(),

    [string]$AdminUser = 'postgres',

    [string]$HostName = 'localhost',

    [int]$Port = 5432
)

$ErrorActionPreference = 'Stop'

if (-not (Get-Command psql -ErrorAction SilentlyContinue)) {
    throw "psql introuvable dans le PATH (installer les outils client PostgreSQL)."
}

$env:PGCLIENTENCODING = 'UTF8'

# Les commandes sont generees par format(%I/%L) puis executees par \gexec : pas d'injection via les parametres.
$sql = @'
SELECT format('CREATE ROLE %I NOLOGIN', :'admins')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'admins') \gexec

SELECT format('CREATE DATABASE %I OWNER %I', :'db', :'admins')
WHERE NOT EXISTS (SELECT 1 FROM pg_database WHERE datname = :'db') \gexec

SELECT format('ALTER DATABASE %I OWNER TO %I', :'db', :'admins') \gexec

SELECT format('CREATE ROLE %I NOLOGIN ADMIN %I', :'group', :'admins')
WHERE NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = :'group') \gexec

SELECT format('REVOKE ALL ON DATABASE %I FROM PUBLIC', :'db') \gexec
SELECT format('GRANT ALL PRIVILEGES ON DATABASE %I TO %I', :'db', :'group') \gexec
SELECT format('GRANT %I TO %I WITH ADMIN OPTION', :'group', :'admins') \gexec

-- Identite applicative et developpeurs : login avec mot de passe egal au nom (mode local du socle)
SELECT format('CREATE ROLE %I LOGIN PASSWORD %L', n, n)
FROM unnest(array_append(string_to_array(:'members', ','), :'client')) AS n
WHERE n <> '' AND NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = n) \gexec

SELECT format('ALTER ROLE %I LOGIN PASSWORD %L', :'client', :'client') \gexec

SELECT format('GRANT %I TO %I', :'group', n)
FROM unnest(array_append(string_to_array(:'members', ','), :'client')) AS n
WHERE n <> '' AND NOT EXISTS (
    SELECT 1 FROM pg_auth_members m
    JOIN pg_roles g ON g.oid = m.roleid
    JOIN pg_roles u ON u.oid = m.member
    WHERE g.rolname = :'group' AND u.rolname = n
) \gexec

\connect :"db"

SELECT format('REVOKE CREATE ON SCHEMA public FROM PUBLIC') \gexec
SELECT format('GRANT ALL PRIVILEGES ON SCHEMA public TO %I', :'group') \gexec
SELECT format('GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO %I', :'group') \gexec
SELECT format('GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO %I', :'group') \gexec
'@

$sql | & psql -X -q -v ON_ERROR_STOP=1 `
    -h $HostName -p $Port -U $AdminUser -d postgres `
    -v "db=$Database" -v "group=$Database-user" -v "admins=psql-admins" `
    -v "client=$ClientName" -v "members=$($Members -join ',')" `
    -f -

if ($LASTEXITCODE -ne 0) {
    throw "Echec de la creation de la base locale (code $LASTEXITCODE)."
}

Write-Host "Base '$Database' prete (proprietaire psql-admins), groupe '$Database-user'."
Write-Host "Membres du groupe : $(@($ClientName) + $Members -join ', ') (mot de passe = nom du role)."
Write-Host "Cote application : azure.client.name=$ClientName et spring.r2dbc.azure.postgresql.use-local-server=true."
