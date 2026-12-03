# Link the project-bootstrap skill into ~/.agents/skills (the only place skills are stored).
# Directory junctions work without admin rights or Developer Mode, unlike symlinks.
# Agents that read their own folder (Claude Code: ~/.claude/skills) get a junction to ~/.agents/skills.
#
# Usage (PowerShell): powershell -ExecutionPolicy Bypass -File install.ps1

$ErrorActionPreference = "Stop"

$Skill = "project-bootstrap"
$Source = Join-Path $PSScriptRoot "skills\$Skill"
$AgentsDir = Join-Path $HOME ".agents\skills"

function Link($target, $path) {
    $item = Get-Item $path -ErrorAction SilentlyContinue
    if ($item) {
        if (-not ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            Write-Host "skip: $path exists and is not a link, remove it manually"
            return
        }
        $item.Delete()
    }
    New-Item -ItemType Junction -Path $path -Target $target | Out-Null
    Write-Host "linked: $path -> $target"
}

New-Item -ItemType Directory -Force -Path $AgentsDir | Out-Null
Link $Source (Join-Path $AgentsDir $Skill)

$ClaudeDir = Join-Path $HOME ".claude\skills"
if (Test-Path $ClaudeDir) {
    Link (Join-Path $AgentsDir $Skill) (Join-Path $ClaudeDir $Skill)
}

Write-Host "`nNext: machine\setup.ps1 (tools), then /project-bootstrap in a new project folder"
