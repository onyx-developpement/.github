<#
.SYNOPSIS
    Declare une base PostgreSQL Azure pour une API existante : Terraform (prod + test) et configuration statique.

.DESCRIPTION
    Reproduit l'etape 1 du skill new-postgresql-database, sans toucher aux clones de l'utilisateur :
    chaque modification est faite dans un worktree temporaire sur origin/main, sur la branche yyyyMMdd-<Key>-database.

    azure-infrastructure (prod et test) :
      - databases/locals.tf : entree <key_tf> = { name = "<Key>-${var.env}" } du serveur psql_nutriset_001 ;
      - api/<App>.modules.tf : reference dans postgresql_flexible_server_databases.
    configuration :
      - spring-config/spring/static/api-<App>/application-{dev,test,prod}.yml :
        spring.r2dbc.azure.postgresql.databases.<Key>.enable-migration: true

    Idempotent : une modification deja presente est ignoree ; une branche deja poussee reprend la PR.
    Le code de l'API (pom, annotations, migrations Flyway) et la base locale restent a faire (voir SKILL.md).

.EXAMPLE
    .\Add-ApiDatabase.ps1 -App extranet -Key extranet -DryRun
#>
[CmdletBinding()]
param(
    # Nom de l'application sans le prefixe api- (ex. extranet, proxy-m3)
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]*$')][string]$App,
    # Cle de la base : psqldb-<Key>-<env>, cle Spring spring.r2dbc.azure.postgresql.databases.<Key>
    [Parameter(Mandatory)][ValidatePattern('^[a-z][a-z0-9-]*$')][string]$Key,
    [string]$InfraPath = 'C:\dev\git\TransverseSI\azure-infrastructure',
    [string]$ConfigurationPath = 'C:\dev\git\TransverseSI\configuration',
    [string]$Server = 'psql_nutriset_001',
    # Affiche le diff sans creer de branche
    [switch]$DryRun,
    # Commit local sans push ni PR
    [switch]$NoPublish
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$keyTf = $Key -replace '-', '_'
$branch = "$(Get-Date -Format 'yyyyMMdd')-$Key-database"
$environments = @('sub-modern-apps-prod', 'sub-modern-apps-test')
$utf8 = New-Object System.Text.UTF8Encoding $false
$pullRequests = [System.Collections.Generic.List[string]]::new()

function Assert-Native([string]$What) {
    if ($LASTEXITCODE -ne 0) { throw "$What en echec (code $LASTEXITCODE)" }
}

function Read-TextFile([string]$Path) {
    $text = [IO.File]::ReadAllText($Path)
    $eol = if ($text -match "`r`n") { "`r`n" } else { "`n" }
    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.AddRange([string[]]($text -split "`r?`n"))
    [pscustomobject]@{ Path = $Path; Lines = $lines; Eol = $eol }
}

function Save-TextFile($File) {
    [IO.File]::WriteAllText($File.Path, ($File.Lines -join $File.Eol), $utf8)
}

function Find-Line($Lines, [string]$Pattern, [int]$From = 0) {
    for ($i = $From; $i -lt $Lines.Count; $i++) { if ($Lines[$i] -match $Pattern) { return $i } }
    -1
}

# databases/locals.tf : entree dans le bloc databases du serveur
function Add-ToLocals([string]$Path) {
    $file = Read-TextFile $Path
    if ((Find-Line $file.Lines "^\s+$keyTf\s*=\s*\{") -ge 0) { Write-Host "[Ignore] $keyTf deja declare dans $Path"; return }
    $serverLine = Find-Line $file.Lines "^\s+$Server\s*=\s*\{\s*$"
    if ($serverLine -lt 0) { throw "Serveur $Server introuvable dans $Path" }
    $open = Find-Line $file.Lines '^\s+databases\s*=\s*\{\s*$' $serverLine
    if ($open -lt 0) { throw "Bloc databases du serveur $Server introuvable dans $Path" }
    $indent = $file.Lines[$open] -replace '\S.*$', ''
    $close = Find-Line $file.Lines "^$indent\}\s*$" ($open + 1)
    if ($close -lt 0) { throw "Fin du bloc databases introuvable dans $Path" }
    $file.Lines.InsertRange($close, [string[]]@(
            "$indent  $keyTf = {"
            "$indent    name = `"$Key-" + '${var.env}"'
            "$indent  }"
        ))
    Save-TextFile $file
}

# api/<App>.modules.tf : reference dans postgresql_flexible_server_databases
function Add-ToModule([string]$Path) {
    $file = Read-TextFile $Path
    $ref = "var.postgresql_flexible_servers.$Server.databases.$keyTf"
    if ((Find-Line $file.Lines "^\s*$([regex]::Escape($ref))\s*,?\s*$") -ge 0) { Write-Host "[Ignore] $ref deja reference dans $Path"; return }
    $open = Find-Line $file.Lines '^\s+postgresql_flexible_server_databases\s*=\s*\[\s*\]?\s*$'
    if ($open -ge 0) {
        $indent = $file.Lines[$open] -replace '\S.*$', ''
        if ($file.Lines[$open] -match '\]\s*$') {
            $file.Lines[$open] = "${indent}postgresql_flexible_server_databases = ["
            $file.Lines.InsertRange($open + 1, [string[]]@("$indent  $ref", "$indent]"))
        }
        else {
            $close = Find-Line $file.Lines '^\s*\]\s*$' ($open + 1)
            if ($close -lt 0) { throw "Fin de postgresql_flexible_server_databases introuvable dans $Path" }
            if ($close -gt $open + 1 -and $file.Lines[$close - 1] -notmatch ',\s*$') { $file.Lines[$close - 1] += ',' }
            $file.Lines.Insert($close, "$indent  $ref")
        }
    }
    else {
        $end = -1
        for ($i = $file.Lines.Count - 1; $i -ge 0; $i--) { if ($file.Lines[$i] -match '^\}\s*$') { $end = $i; break } }
        if ($end -lt 0) { throw "Fin du module introuvable dans $Path" }
        $file.Lines.InsertRange($end, [string[]]@('', '  postgresql_flexible_server_databases = [', "    $ref", '  ]'))
    }
    Save-TextFile $file
}

# application-<env>.yml : enable-migration sous spring.r2dbc.azure.postgresql.databases.<Key>
function Add-ToSpringConfig([string]$Path) {
    $block = [string[]]@(
        '  r2dbc:'
        '    azure:'
        '      postgresql:'
        '        databases:'
        "          ${Key}:"
        '            enable-migration: true'
    )
    if (-not (Test-Path $Path)) {
        New-Item -ItemType Directory -Force -Path (Split-Path $Path) | Out-Null
        [IO.File]::WriteAllText($Path, ((@('spring:') + $block + '') -join "`n"), $utf8)
        return
    }
    $file = Read-TextFile $Path
    if ((Find-Line $file.Lines '^  r2dbc:\s*$') -ge 0) {
        if ((Find-Line $file.Lines "^          $([regex]::Escape($Key)):\s*$") -ge 0) { Write-Host "[Ignore] $Key deja configure dans $Path"; return }
        $databases = Find-Line $file.Lines '^        databases:\s*$'
        if ($databases -lt 0) { throw "Bloc spring.r2dbc sans databases dans $Path : ajouter databases.$Key.enable-migration a la main" }
        $file.Lines.InsertRange($databases + 1, [string[]]($block | Select-Object -Skip 4))
        Save-TextFile $file
        return
    }
    $spring = Find-Line $file.Lines '^spring:\s*$'
    if ($spring -ge 0) { $file.Lines.InsertRange($spring + 1, $block) }
    else {
        $at = $file.Lines.Count
        if ($at -gt 0 -and $file.Lines[$at - 1] -eq '') { $at-- }
        $file.Lines.InsertRange($at, [string[]](@('spring:') + $block))
    }
    Save-TextFile $file
}

function Publish-PullRequest([string]$RepoPath, [string]$Title, [string]$Body) {
    $previous = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    Push-Location $RepoPath
    try {
        $open = gh pr list --head $branch --state open --json url | ConvertFrom-Json
        Assert-Native "gh pr list $branch"
        if ($open) { Write-Host "[Ignore] PR deja ouverte : $($open[0].url)"; $pullRequests.Add($open[0].url); return }
        $url = gh pr create --base main --head $branch --title $Title --body $Body
        Assert-Native "gh pr create $RepoPath"
        $url = $url | Select-Object -Last 1
        Write-Host "[OK] PR : $url"
        $pullRequests.Add($url)
    }
    finally {
        Pop-Location
        $ErrorActionPreference = $previous
    }
}

# Worktree temporaire sur origin/main, edition, puis diff (DryRun) ou commit + push + PR
function Invoke-RepoChange {
    param([string]$RepoPath, [scriptblock]$Edit, [string]$Message, [string]$Title, [string]$Body, [scriptblock]$Check)

    git -C $RepoPath fetch origin main --quiet
    Assert-Native "git fetch $RepoPath"
    if ($Check) { & $Check }

    $remoteBranch = git -C $RepoPath ls-remote --heads origin $branch
    Assert-Native 'git ls-remote'
    git -C $RepoPath rev-parse --verify --quiet "refs/heads/$branch" | Out-Null
    $localBranch = $LASTEXITCODE -eq 0
    if ($remoteBranch -or $localBranch) {
        if ($DryRun -or $NoPublish) { Write-Host "[Ignore] Branche $branch deja existante dans $RepoPath"; return }
        if (-not $remoteBranch) { git -C $RepoPath push -u origin $branch; Assert-Native 'git push' }
        Publish-PullRequest $RepoPath $Title $Body
        return
    }

    $work = Join-Path ([IO.Path]::GetTempPath()) "db-$Key-$(Get-Random)"
    if ($DryRun) { git -C $RepoPath worktree add --detach --quiet $work origin/main }
    else { git -C $RepoPath worktree add --quiet -b $branch $work origin/main }
    Assert-Native 'git worktree add'
    $committed = $false
    try {
        & $Edit $work
        git -c core.safecrlf=false -C $work add -A
        Assert-Native 'git add'
        $changed = @(git -C $work diff --cached --name-only)
        if ($changed.Count -eq 0) { Write-Host "[Ignore] Rien a modifier dans $RepoPath"; return }
        if ($DryRun) {
            Write-Host "[DryRun] $RepoPath" -ForegroundColor Cyan
            git -C $work --no-pager diff --cached
            return
        }
        $tf = @($changed | Where-Object { $_ -like '*.tf' } | ForEach-Object { Join-Path $work $_ })
        if ($tf.Count -gt 0 -and (Get-Command terraform -ErrorAction SilentlyContinue)) {
            terraform fmt @tf | Out-Null
            git -c core.safecrlf=false -C $work add -A
        }
        git -C $work commit --quiet -m $Message
        Assert-Native 'git commit'
        $committed = $true
        if ($NoPublish) { Write-Host "Branche $branch committee localement dans $RepoPath (NoPublish)."; return }
        git -C $work push -u origin $branch
        Assert-Native 'git push'
    }
    finally {
        git -C $RepoPath worktree remove --force $work
        # Branche vide (rien a modifier ou echec avant commit) : suppression pour permettre un nouveau run
        if (-not $DryRun -and -not $committed) {
            git -C $RepoPath rev-parse --verify --quiet "refs/heads/$branch" | Out-Null
            if ($LASTEXITCODE -eq 0) { git -C $RepoPath branch -D --quiet $branch }
        }
    }
    Publish-PullRequest $RepoPath $Title $Body
}

# Fichier du module de l'API sur origin/main (<App>.modules.tf, sinon <App>.tf)
function Get-ModuleRelPath([string]$EnvDir) {
    foreach ($name in "$App.modules.tf", "$App.tf") {
        $rel = "terraform/infra/$EnvDir/api/$name"
        if (git -C $InfraPath ls-tree --name-only origin/main -- $rel) { return $rel }
    }
    throw "Module de l'API $App absent de $EnvDir/api sur origin/main : merger d'abord la PR infra de l'API"
}

$modules = @{}
Invoke-RepoChange -RepoPath $InfraPath `
    -Check { foreach ($envDir in $environments) { $modules[$envDir] = Get-ModuleRelPath $envDir } } `
    -Edit {
        param($root)
        foreach ($envDir in $environments) {
            Add-ToLocals (Join-Path $root "terraform/infra/$envDir/databases/locals.tf")
            Add-ToModule (Join-Path $root $modules[$envDir])
        }
    } `
    -Message "feat(infra): base PostgreSQL $Key pour l'API $App" `
    -Title "feat(infra): base psqldb-$Key pour api-$App" `
    -Body "Base psqldb-$Key-<env> sur $Server (prod et test), rattachee a l'API $App (roles PostgreSQL crees par AfterTerraformApply)."

Invoke-RepoChange -RepoPath $ConfigurationPath `
    -Edit {
        param($root)
        foreach ($envName in 'dev', 'test', 'prod') {
            Add-ToSpringConfig (Join-Path $root "spring-config/spring/static/api-$App/application-$envName.yml")
        }
    } `
    -Message "feat(api-$App): migrations Flyway de la base $Key" `
    -Title "feat(api-$App): enable-migration pour la base $Key" `
    -Body "Active Flyway pour spring.r2dbc.azure.postgresql.databases.$Key (dev, test, prod). L'URL est generee par Terraform apres l'apply."

Write-Host ''
Write-Host "=== Base $Key pour api-$App $(if ($DryRun) { '(DryRun)' }) ===" -ForegroundColor Cyan
$pullRequests | Sort-Object -Unique | ForEach-Object { Write-Host "  $_" }
Write-Host 'Reste a faire : merger + apply de la PR infra, puis code de l''API, base locale (New-LocalDatabase.ps1) et Debezium si besoin.'
