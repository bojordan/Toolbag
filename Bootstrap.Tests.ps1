$ErrorActionPreference = 'Stop'
$testRoot = Join-Path ([System.IO.Path]::GetTempPath()) ('Toolbag-bootstrap-' + [guid]::NewGuid())

try {
    & "$PSScriptRoot\Bootstrap.ps1" -DocumentsPath $testRoot
    $coreStub = Join-Path $testRoot 'PowerShell\profile.ps1'
    $desktopStub = Join-Path $testRoot 'WindowsPowerShell\profile.ps1'
    $stub = Get-Content -LiteralPath $coreStub -Raw
    if ($stub -ne (Get-Content -LiteralPath $desktopStub -Raw)) {
        throw 'PowerShell editions received different stubs.'
    }

    $tokens = $null
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($stub, [ref]$tokens, [ref]$parseErrors)
    if ($parseErrors.Count) { throw "Generated stub does not parse: $parseErrors" }
    $assignment = $ast.Find({
        param($node)
        $node -is [System.Management.Automation.Language.AssignmentStatementAst] -and
            $node.Left.Extent.Text -eq '$ToolbagProfile'
    }, $true)
    if (-not $assignment) { throw 'Generated stub has no profile resolution.' }
    $resolve = [scriptblock]::Create($assignment.Extent.Text)

    $d = 'D:\src\Repos\Toolbag\PowerShell\profile.ps1'
    $c = 'C:\src\Repos\Toolbag\PowerShell\profile.ps1'
    $q = 'Q:\Toolbag\PowerShell\profile.ps1'
    foreach ($case in @(
        @{ Available = @($c); Expected = $c }
        @{ Available = @($q); Expected = $q }
        @{ Available = @($d, $c, $q); Expected = $d }
        @{ Available = @($c, $q); Expected = $c }
        @{ Available = @(); Expected = $null }
    )) {
        & {
            param($case, $resolve)
            function Test-Path {
                param([string] $LiteralPath, [string] $PathType)
                if ($PathType -ne 'Leaf') { throw 'Profile lookup must require a file.' }
                return $LiteralPath -in $case.Available
            }
            . $resolve
            if ($ToolbagProfile -ne $case.Expected) {
                throw "Expected '$($case.Expected)', got '$ToolbagProfile'."
            }
        } $case $resolve
    }

    & {
        function Test-Path { return $false }
        $warnings = @(& ([scriptblock]::Create($stub)) 3>&1)
        if ($warnings.Count -ne 1 -or $warnings[0] -isnot [System.Management.Automation.WarningRecord]) {
            throw 'Missing profiles must produce an explicit warning.'
        }
    }

    Write-Host 'PASS: both editions; C:, Q:, D: and mixed layouts; missing-profile warning.'
} finally {
    foreach ($relative in @('PowerShell\profile.ps1', 'WindowsPowerShell\profile.ps1')) {
        $path = Join-Path $testRoot $relative
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
    foreach ($relative in @('PowerShell', 'WindowsPowerShell')) {
        $path = Join-Path $testRoot $relative
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path }
    }
    if (Test-Path -LiteralPath $testRoot) { Remove-Item -LiteralPath $testRoot }
}
