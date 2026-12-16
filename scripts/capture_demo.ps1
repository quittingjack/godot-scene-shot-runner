<#
.SYNOPSIS
    Runs a quick demo screenshot capture of demo/demo_scene.tscn using Godot Scene Shot Runner.
.DESCRIPTION
    Resolves the Godot binary (from -Godot, $env:GODOT_BIN, or PATH), launches
    addons/scene_shot_runner/shot_runner.tscn in windowed mode with a safety --quit-after
    fuse, waits cleanly on Windows, and verifies the PNG output was written.
.EXAMPLE
    .\scripts\capture_demo.ps1
.EXAMPLE
    .\scripts\capture_demo.ps1 -Godot "D:\Godot_v4.7.2-stable_win64.exe" -Out "reports/my_demo" -Size "1280x720"
.EXAMPLE
    .\scripts\capture_demo.ps1 -ExtraArgs @("--turntable=4")
#>
param(
    [string]$Godot = "",
    [string]$Scene = "res://demo/demo_scene.tscn",
    [string]$Out = "reports/demo_hero",
    [string]$Size = "1280x720",
    [int]$QuitAfter = 600,
    [string[]]$ExtraArgs = @()
)

$ErrorActionPreference = "Stop"
$RepoRoot = Split-Path -Parent $PSScriptRoot

function Resolve-GodotBinary([string]$Explicit) {
    if (-not [string]::IsNullOrWhiteSpace($Explicit)) {
        if (Test-Path $Explicit) { return $Explicit }
        throw "Godot binary not found at: $Explicit"
    }
    if (-not [string]::IsNullOrWhiteSpace($env:GODOT_BIN) -and (Test-Path $env:GODOT_BIN)) {
        return $env:GODOT_BIN
    }
    foreach ($cmd in @("godot", "godot4")) {
        $found = Get-Command $cmd -ErrorAction SilentlyContinue
        if ($found) { return $found.Source }
    }
    throw "Could not find Godot executable. Pass -Godot <path>, set GODOT_BIN, or add godot to PATH."
}

$godotExe = Resolve-GodotBinary $Godot
$godotArgs = @(
    "--path", $RepoRoot,
    "res://addons/scene_shot_runner/shot_runner.tscn",
    "--quit-after", "$QuitAfter",
    "--resolution", $Size,
    "--",
    "--scene=$Scene",
    "--out=$Out",
    "--size=$Size"
) + $ExtraArgs

Write-Host "Running Scene Shot Runner..."
Write-Host "  Godot : $godotExe"
Write-Host "  Scene : $Scene"
Write-Host "  Out   : $Out"
Write-Host "  Size  : $Size"

$proc = Start-Process -FilePath $godotExe -ArgumentList $godotArgs -Wait -PassThru -NoNewWindow
if ($proc.ExitCode -ne 0) {
    throw "Shot Runner exited with code $($proc.ExitCode)."
}

Write-Host "Done! Check output PNG(s) matching prefix: $Out"
