$ErrorActionPreference = 'SilentlyContinue'

function Write-Section([string] $Title) {
    Write-Host ''
    Write-Host ("  {0}" -f $Title.ToUpperInvariant()) -ForegroundColor Cyan
}

function Write-Row([string] $Command, [string] $Description) {
    Write-Host ("  {0,-27}" -f $Command) -NoNewline -ForegroundColor Yellow
    Write-Host $Description -ForegroundColor DarkGray
}

Clear-Host
Write-Host '  RIO // QUICKDECK' -ForegroundColor Magenta
Write-Host ('  {0}  |  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm'), (Get-Location)) -ForegroundColor DarkCyan

Write-Section 'Maintain the workstation'
Write-Row 'workstation-update' 'preview baseline WinGet updates'
Write-Row 'workstation-update -Upgrade' 'apply reviewed baseline updates'
Write-Row 'dots' 'open the Workstation checkout'
Write-Row 'apps-preview / apps-check' 'preview apps or validate catalog IDs'
Write-Row '.\scripts\health.ps1' 'check Workstation from its root'

Write-Section 'Navigate and find'
Write-Row 'eza -la --git' 'rich directory listing'
Write-Row 'rg pattern' 'search file contents'
Write-Row 'fd name' 'find files by name'
Write-Row 'fzf' 'interactive fuzzy picker'

Write-Section 'View, code, and git'
Write-Row 'bat file' 'syntax-highlighted file view'
Write-Row 'glow file.md' 'render Markdown'
Write-Row 'edit .' 'open the current directory in Zed'
Write-Row 'git status / git diff' 'inspect repository changes'
Write-Row 'gh pr status' 'GitHub pull-request status'

Write-Section 'Media helpers'
Write-Row 'dl URL' 'download media with yt-dlp'

Write-Section 'Rio controls'
Write-Row 'Alt+\  /  Alt+-' 'split right / down'
Write-Row 'Alt+H J K L' 'move through panes'
Write-Row 'Alt+Shift+Arrow' 'resize panes'
Write-Row 'Alt+1..8' 'jump directly to a tab'
Write-Row 'Ctrl+Shift+T' 'new tab'
Write-Row 'Ctrl+Shift+W / X' 'close tab / pane'
Write-Row 'Ctrl+Shift+P' 'command palette'
Write-Row 'Ctrl+G / rio-cheats' 'redraw this quick sheet'
Write-Host ''
