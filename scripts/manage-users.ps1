[CmdletBinding()]
param(
    [Parameter(Mandatory, Position = 0)]
    [ValidateSet('add', 'remove', 'list')]
    [string]$Command,

    [Parameter()]
    [string]$User,

    [Parameter()]
    [string]$Password,

    [Parameter()]
    [ValidateSet('scram-sha-256', 'scram-sha-1', 'plain', 'login')]
    [string]$Type = 'scram-sha-256'
)

$ErrorActionPreference = 'Stop'

$SecretFile = Join-Path $PSScriptRoot '..' 'k8s' 'base' 'secret.yaml' | Resolve-Path -ErrorAction SilentlyContinue
if (-not $SecretFile) {
    $SecretFile = Join-Path $PSScriptRoot '..' 'k8s' 'base' 'secret.yaml'
}

function New-Password {
    $bytes = [byte[]]::new(24)
    [System.Security.Cryptography.RandomNumberGenerator]::Fill($bytes)
    [Convert]::ToBase64String($bytes)
}

function Get-CurrentUsers {
    if (-not (Test-Path $SecretFile)) {
        return @()
    }
    $lines = Get-Content $SecretFile
    $inUsers = $false
    $users = @()
    foreach ($line in $lines) {
        if ($line -match '^\s{2}users:\s*\|') {
            $inUsers = $true
            continue
        }
        if ($inUsers) {
            if ($line -match '^\s{4}\S') {
                $users += $line.TrimStart()
            } else {
                break
            }
        }
    }
    $users
}

function Get-TlsBlock {
    if (-not (Test-Path $SecretFile)) {
        return ''
    }
    $lines = Get-Content $SecretFile
    $tlsStarted = $false
    $tlsLines = @()
    foreach ($line in $lines) {
        if ($line -match '^\s{2}tls\.') {
            $tlsStarted = $true
        }
        if ($tlsStarted) {
            $tlsLines += $line
        }
    }
    $tlsLines -join "`n"
}

function Write-Secret {
    param([string[]]$Users)

    $usersBlock = ($Users | Where-Object { $_ -ne '' } | ForEach-Object { "    $_" }) -join "`n"
    $tlsBlock = Get-TlsBlock

    $content = @"
apiVersion: v1
kind: Secret
metadata:
  name: postfix-relay-credentials
type: Opaque
stringData:
  users: |
$usersBlock
$tlsBlock
"@
    Set-Content -Path $SecretFile -Value $content -NoNewline
    # Ensure trailing newline
    Add-Content -Path $SecretFile -Value ''
}

switch ($Command) {
    'add' {
        if (-not $User) {
            Write-Error 'The -User parameter is required for add.'
        }

        if (-not $Password) {
            $Password = New-Password
            Write-Host "Generated password for '$User': $Password"
        }

        $current = Get-CurrentUsers
        $updated = @($current | Where-Object { $_ -notmatch "^${User}:" -and $_ -ne '' })
        $updated += "${User}:${Password}"

        Write-Secret $updated

        Write-Host ''
        Write-Host "Added user '$User' to $(Split-Path $SecretFile -Leaf)."
        Write-Host "Auth type: $Type"
        Write-Host ''
        Write-Host 'Client configuration:'
        Write-Host "  Server:    <relay-host>:587"
        Write-Host "  Username:  $User"
        Write-Host "  Password:  $Password"
        Write-Host "  Auth:      $($Type.ToUpper())"
        Write-Host '  TLS:       STARTTLS'
        Write-Host ''
        Write-Host 'Commit and push for FluxCD to apply.'
    }

    'remove' {
        if (-not $User) {
            Write-Error 'The -User parameter is required for remove.'
        }

        $current = Get-CurrentUsers
        $updated = @($current | Where-Object { $_ -notmatch "^${User}:" -and $_ -ne '' })

        Write-Secret $updated

        Write-Host "Removed user '$User' from $(Split-Path $SecretFile -Leaf)."
        Write-Host 'Commit and push for FluxCD to apply.'
    }

    'list' {
        $current = Get-CurrentUsers
        if (-not $current -or ($current.Count -eq 0)) {
            Write-Host "No users found in $(Split-Path $SecretFile -Leaf)."
            return
        }
        Write-Host "Users in $(Split-Path $SecretFile -Leaf):"
        foreach ($entry in $current) {
            if ($entry -ne '') {
                $username = ($entry -split ':')[0]
                Write-Host "  $username"
            }
        }
    }
}
