# Machine setup for Windows: tools every project from develop-bootstrap needs.
# Idempotent: installed tools with the right version are skipped.
#
# Usage (PowerShell): powershell -ExecutionPolicy Bypass -File machine\setup.ps1

$ErrorActionPreference = "Stop"

# versions.env -> hashtable
$Versions = @{}
Get-Content (Join-Path $PSScriptRoot "versions.env") | ForEach-Object {
    if ($_ -match '^\s*([A-Z0-9_]+)=(.*)$') { $Versions[$Matches[1]] = $Matches[2].Trim() }
}

$BinDir = if ($env:BIN_DIR) { $env:BIN_DIR } else { Join-Path $HOME ".local\bin" }
New-Item -ItemType Directory -Force -Path $BinDir | Out-Null

function Log($msg) { Write-Host "`n==> $msg" }
function Have($cmd) { [bool](Get-Command $cmd -ErrorAction SilentlyContinue) }

function Add-UserPath($dir) {
    $userPath = [Environment]::GetEnvironmentVariable("Path", "User")
    if (($userPath -split ";") -notcontains $dir) {
        [Environment]::SetEnvironmentVariable("Path", "$dir;$userPath", "User")
        Write-Host "added $dir to the user PATH (restart the terminal)"
    }
    if (($env:Path -split ";") -notcontains $dir) { $env:Path = "$dir;$env:Path" }
}

# Download a release zip, verify the pinned checksum, put the binary into BinDir
function Install-Pinned($name, $version, $url, $sha, $versionArgs) {
    if (Have $name) {
        $out = & $name @versionArgs 2>$null | Out-String
        if ($out -match [regex]::Escape($version)) {
            Write-Host "$name ${version}: already installed"
            return
        }
    }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $zip = Join-Path $tmp "archive.zip"
    Invoke-WebRequest -Uri $url -OutFile $zip -UseBasicParsing
    $actual = (Get-FileHash -Algorithm SHA256 $zip).Hash.ToLower()
    if ($actual -ne $sha.ToLower()) {
        Remove-Item -Recurse -Force $tmp
        throw "checksum mismatch for $url"
    }
    Expand-Archive -Path $zip -DestinationPath $tmp
    $exe = Get-ChildItem -Path $tmp -Recurse -Filter "$name.exe" | Select-Object -First 1
    Copy-Item $exe.FullName (Join-Path $BinDir "$name.exe") -Force
    Remove-Item -Recurse -Force $tmp
    Write-Host "$name ${version}: installed into $BinDir (checksum verified)"
}

# opencommit fork from a pinned commit archive (npm 12 refuses git dependencies)
function Install-OpenCommit {
    $marker = Join-Path $HOME ".local\share\develop-bootstrap\opencommit.commit"
    $commit = $Versions.OPENCOMMIT_COMMIT
    if ((Have "oco") -and (Test-Path $marker) -and ((Get-Content $marker -Raw).Trim() -eq $commit)) {
        Write-Host "opencommit $($commit.Substring(0, 12)): already installed"
        return
    }
    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid())
    New-Item -ItemType Directory -Path $tmp | Out-Null
    $archive = Join-Path $tmp "opencommit.tar.gz"
    Invoke-WebRequest -Uri "https://github.com/$($Versions.OPENCOMMIT_REPO)/archive/$commit.tar.gz" -OutFile $archive -UseBasicParsing
    if ((Get-FileHash -Algorithm SHA256 $archive).Hash.ToLower() -ne $Versions.OPENCOMMIT_SHA256.ToLower()) {
        Remove-Item -Recurse -Force $tmp
        throw "checksum mismatch for opencommit archive"
    }
    npm install --global $archive
    Remove-Item -Recurse -Force $tmp
    New-Item -ItemType Directory -Force -Path (Split-Path $marker) | Out-Null
    Set-Content -Path $marker -Value $commit
    Write-Host "opencommit $($commit.Substring(0, 12)): installed (checksum verified)"
}

# -------------------------------------------------------------------------------------
Log "Package manager tools (winget)"
# -------------------------------------------------------------------------------------
if (-not (Have "winget")) { throw "winget is required (App Installer from Microsoft Store)" }
$WingetPackages = [ordered]@{
    git  = "Git.Git"
    uv   = "astral-sh.uv"
    just = "Casey.Just"
    node = "OpenJS.NodeJS.LTS"
    pnpm = "pnpm.pnpm"
}
foreach ($cmd in $WingetPackages.Keys) {
    if (Have $cmd) { Write-Host "${cmd}: already installed" }
    else { winget install --exact --id $WingetPackages[$cmd] --accept-source-agreements --accept-package-agreements }
}

# -------------------------------------------------------------------------------------
Log "Pinned binaries (checksums from versions.env)"
# -------------------------------------------------------------------------------------
Add-UserPath $BinDir
$v = $Versions
Install-Pinned "trivy" $v.TRIVY_VERSION `
    "https://github.com/aquasecurity/trivy/releases/download/v$($v.TRIVY_VERSION)/trivy_$($v.TRIVY_VERSION)_windows-64bit.zip" `
    $v.TRIVY_SHA256_WINDOWS_AMD64 @("--version")
Install-Pinned "gitleaks" $v.GITLEAKS_VERSION `
    "https://github.com/gitleaks/gitleaks/releases/download/v$($v.GITLEAKS_VERSION)/gitleaks_$($v.GITLEAKS_VERSION)_windows_x64.zip" `
    $v.GITLEAKS_SHA256_WINDOWS_AMD64 @("version")
Install-Pinned "ast-index" $v.AST_INDEX_VERSION `
    "https://github.com/defendend/Claude-ast-index-search/releases/download/v$($v.AST_INDEX_VERSION)/ast-index-v$($v.AST_INDEX_VERSION)-windows-x86_64.zip" `
    $v.AST_INDEX_SHA256_WINDOWS_AMD64 @("--version")

# -------------------------------------------------------------------------------------
Log "Python tools (uv tool)"
# -------------------------------------------------------------------------------------
if ((Have "copier") -and ((copier --version) -match [regex]::Escape($v.COPIER_VERSION))) {
    Write-Host "copier $($v.COPIER_VERSION): already installed"
} else {
    uv tool install --force "copier==$($v.COPIER_VERSION)"
}

# -------------------------------------------------------------------------------------
Log "Node tools (npm global)"
# -------------------------------------------------------------------------------------
if (Have "npm") {
    Install-OpenCommit
    if ((Have "openspec") -and ((openspec --version) -eq $v.OPENSPEC_VERSION)) {
        Write-Host "openspec $($v.OPENSPEC_VERSION): already installed"
    } else {
        npm install --global "@fission-ai/openspec@$($v.OPENSPEC_VERSION)"
    }
} else {
    Write-Host "warn: npm not found (restart the terminal after installing Node.js and run again)"
}

# -------------------------------------------------------------------------------------
Log "Git settings for Windows"
# -------------------------------------------------------------------------------------
# LF in the working tree is enforced per project by .gitattributes; this keeps git from converting on its own
git config --global core.autocrlf false
git config --global core.longpaths true
Write-Host "done"
