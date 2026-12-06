function Show-StarterBanner {
    [CmdletBinding()]
    param(
        [string]$EntryPoint = ".\install.ps1",
        [string]$Version = ""
    )

    $rows = @(
        "███████╗██╗   ██╗██╗     ██╗     ",
        "██╔════╝██║   ██║██║     ██║     ",
        "█████╗  ██║   ██║██║     ██║     ",
        "██╔══╝  ██║   ██║██║     ██║     ",
        "██║     ╚██████╔╝███████╗███████╗",
        "╚═╝      ╚═════╝ ╚══════╝╚══════╝",
        "",
        "███████╗██████╗ ███████╗ ██████╗██╗  ██╗██╗████████╗",
        "██╔════╝██╔══██╗██╔════╝██╔════╝██║ ██╔╝██║╚══██╔══╝",
        "███████╗██████╔╝█████╗  ██║     █████╔╝ ██║   ██║   ",
        "╚════██║██╔═══╝ ██╔══╝  ██║     ██╔═██╗ ██║   ██║   ",
        "███████║██║     ███████╗╚██████╗██║  ██╗██║   ██║   ",
        "╚══════╝╚═╝     ╚══════╝ ╚═════╝╚═╝  ╚═╝╚═╝   ╚═╝   "
    )
    $colors = @(
        "Blue", "Blue", "Cyan", "Cyan", "Yellow", "White", "White",
        "Blue", "Blue", "Cyan", "Cyan", "Yellow", "White"
    )

    $useColor = -not $env:NO_COLOR
    try { if ([Console]::IsOutputRedirected) { $useColor = $false } } catch {}

    Write-Host ""
    for ($index = 0; $index -lt $rows.Count; $index++) {
        if ($useColor) { Write-Host $rows[$index] -ForegroundColor $colors[$index] }
        else { Write-Host $rows[$index] }
    }
    $versionSuffix = if ($Version) { " v$Version" } else { "" }
    if ($useColor) {
        Write-Host ("`n          Full Speckit - Spec-Driven Delivery Toolkit{0}" -f $versionSuffix) -ForegroundColor Yellow
        Write-Host ("              Run '{0} -Help' for usage information`n" -f $EntryPoint) -ForegroundColor Gray
    }
    else {
        Write-Host ("`nFull Speckit - Spec-Driven Delivery Toolkit{0}" -f $versionSuffix)
        Write-Host ("Run '{0} -Help' for usage information`n" -f $EntryPoint)
    }
}

