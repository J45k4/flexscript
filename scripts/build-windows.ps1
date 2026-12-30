# Rebuild natively when a Windows compiler is available. For the first build
# -LinuxCompiler accepts a verified Flexscript compiler path inside WSL.
[CmdletBinding(DefaultParameterSetName='Windows')]
param(
    [Parameter(ParameterSetName='Windows')]
    [string]$Compiler,
    [Parameter(Mandatory, ParameterSetName='Linux')]
    [string]$LinuxCompiler,
    [Parameter(ParameterSetName='Linux')]
    [string]$Distribution
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath "$PSScriptRoot\..").FullName
if (!$LinuxCompiler) {
    if (!$Compiler) { $Compiler = Join-Path $root 'build\flexscript.exe' }
    if (!(Test-Path -LiteralPath $Compiler -PathType Leaf)) {
        throw 'Supply -Compiler path\to\flexscript.exe or -LinuxCompiler /path/to/flexscript for the first build.'
    }
    $Compiler = (Get-Item -LiteralPath $Compiler).FullName
}

$id = [guid]::NewGuid().ToString('N')
$cross = "build/cross-$id"
$first = "build/first-$id.exe"
$second = "build/second-$id.exe"
$third = "build/third-$id.exe"
$savedLib = $env:FLEXSCRIPT_LIB
Push-Location -LiteralPath $root
try {
    [void][IO.Directory]::CreateDirectory((Join-Path $root 'build'))
    $env:FLEXSCRIPT_LIB = Join-Path $root 'libs'
    if ($LinuxCompiler) {
        $options = @('--cd', $root)
        if ($Distribution) { $options += @('--distribution', $Distribution) }
        & wsl.exe @options --exec $LinuxCompiler compiler/main.flex -o $cross
        if ($LASTEXITCODE) { throw 'Failed to build the Linux cross compiler in WSL.' }
        & wsl.exe @options --exec "./$cross" --target windows-x86_64 compiler/main.flex -o $first
    } else {
        & $Compiler --target windows-x86_64 compiler/main.flex -o $first
    }
    if ($LASTEXITCODE) { throw 'Failed to build the first Windows compiler.' }

    # The seed may emit different code. The next two generations must agree.
    & ".\$first" compiler/main.flex -o $second
    if ($LASTEXITCODE) { throw 'Failed to build Windows stage 2.' }
    & ".\$second" compiler/main.flex -o $third
    if ($LASTEXITCODE) { throw 'Failed to build Windows stage 3.' }
    if ((Get-FileHash -LiteralPath $second).Hash -ne (Get-FileHash -LiteralPath $third).Hash) {
        throw 'Windows compiler stages 2 and 3 differ.'
    }
    & "$PSScriptRoot\test-windows.ps1" -Compiler $third
    Move-Item -LiteralPath $third -Destination 'build/flexscript.exe' -Force
    Write-Output 'Built build\flexscript.exe. Native compiler stages 2 and 3 match.'
} finally {
    foreach ($file in $cross, $first, $second, $third) {
        if (Test-Path -LiteralPath $file -PathType Leaf) { Remove-Item -LiteralPath $file -Force }
    }
    $env:FLEXSCRIPT_LIB = $savedLib
    Pop-Location
}
