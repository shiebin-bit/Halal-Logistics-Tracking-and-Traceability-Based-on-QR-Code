[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [string]$ProjectId,

    [Parameter(Mandatory = $true)]
    [string]$WorkloadIdentityProvider,

    [Parameter(Mandatory = $true)]
    [string]$DeployServiceAccount,

    [string]$Repository = "shiebin-bit/Halal-Logistics-Tracking-and-Traceability-Based-on-QR-Code",
    [string]$InstanceName = "halaltrack-demo",
    [string]$Zone = "asia-southeast1-b",
    [string]$DeployDirectory = "/opt/halaltrack",
    [string]$GhcrUsername = "shiebin-bit",
    [string]$GhcrImage = "ghcr.io/shiebin-bit/halal-track-backend",
    [string]$ProductionUrl = "https://halaltrack.shiebindev.com",
    [switch]$SkipGhcrToken
)

$ErrorActionPreference = "Stop"

if (-not (Get-Command gh -ErrorAction SilentlyContinue)) {
    throw "GitHub CLI is not installed."
}

gh auth status *> $null
if ($LASTEXITCODE -ne 0) {
    throw "GitHub CLI is not authenticated. Run gh auth login first."
}

$variables = [ordered]@{
    GCP_PROJECT_ID                    = $ProjectId
    GCP_WORKLOAD_IDENTITY_PROVIDER   = $WorkloadIdentityProvider
    GCP_DEPLOY_SERVICE_ACCOUNT       = $DeployServiceAccount
    GCE_INSTANCE_NAME                = $InstanceName
    GCE_ZONE                         = $Zone
    GCE_DEPLOY_DIR                   = $DeployDirectory
    GHCR_USERNAME                    = $GhcrUsername
    GHCR_IMAGE                       = $GhcrImage
    PRODUCTION_URL                   = $ProductionUrl
}

foreach ($entry in $variables.GetEnumerator()) {
    gh variable set $entry.Key --repo $Repository --body $entry.Value
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to set GitHub variable $($entry.Key)."
    }
}

if (-not $SkipGhcrToken) {
    $secureToken = Read-Host "GHCR personal access token (classic, read:packages only)" -AsSecureString
    $tokenPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureToken)
    try {
        $plainToken = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($tokenPointer)
        if ([string]::IsNullOrWhiteSpace($plainToken)) {
            throw "GHCR token cannot be empty."
        }
        $plainToken | gh secret set GHCR_TOKEN --repo $Repository
        if ($LASTEXITCODE -ne 0) {
            throw "Failed to set GitHub secret GHCR_TOKEN."
        }
    }
    finally {
        if ($tokenPointer -ne [IntPtr]::Zero) {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($tokenPointer)
        }
        $plainToken = $null
    }
}

Write-Output "GitHub Actions variables configured for $Repository."
if ($SkipGhcrToken) {
    Write-Warning "GHCR_TOKEN was not changed."
}
