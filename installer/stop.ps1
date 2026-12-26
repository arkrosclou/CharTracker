# Stops CharTracker: only processes whose executable is inside its folder.
param([string]$Dir = $PSScriptRoot)

$root = $Dir.TrimEnd('\') + '\'
Get-Process -Name pythonw, python, CharTracker -ErrorAction SilentlyContinue |
    Where-Object { $_.Path -and $_.Path.StartsWith($root, [StringComparison]::OrdinalIgnoreCase) } |
    Stop-Process -Force
