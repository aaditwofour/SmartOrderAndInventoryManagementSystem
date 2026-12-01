param(
    [Parameter(Mandatory = $true)]
    [string]$TargetOrg
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$seedFiles = @(
    (Join-Path $projectRoot 'seed-data.apex'),
    (Join-Path $PSScriptRoot 'seed-buyer-demo.apex'),
    (Join-Path $PSScriptRoot 'seed-expanded-demo.apex')
)

foreach ($seedFile in $seedFiles) {
    if (-not (Test-Path -LiteralPath $seedFile)) {
        throw "Seed file not found: $seedFile"
    }

    Write-Host "Seeding $([System.IO.Path]::GetFileName($seedFile)) into $TargetOrg"
    & sf apex run --target-org $TargetOrg --file $seedFile
    if ($LASTEXITCODE -ne 0) {
        throw "Salesforce seeding failed for $seedFile with exit code $LASTEXITCODE"
    }
}

Write-Host 'Project sample data seeding completed.'
