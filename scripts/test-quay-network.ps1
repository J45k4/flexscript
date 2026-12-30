# Real, separate loopback processes. The first server line is the ephemeral
# port, so parallel test runs do not race to find a free one.
[CmdletBinding(DefaultParameterSetName='Compile')]
param(
    [Parameter(ParameterSetName='Compile')][string]$Compiler,
    [Parameter(Mandatory, ParameterSetName='Run')][string]$Program
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath "$PSScriptRoot\..").FullName
$compile = $PSCmdlet.ParameterSetName -eq 'Compile'
if ($compile) {
    if (!$Compiler) { $Compiler = Join-Path $root 'build/flexscript.exe' }
    $Compiler = (Get-Item -LiteralPath $Compiler).FullName
    $program = Join-Path $root ("build/quay-network-{0}.exe" -f [Guid]::NewGuid().ToString('N'))
} else {
    $program = (Get-Item -LiteralPath $Program).FullName
}
$children = [Collections.Generic.List[Diagnostics.Process]]::new()

function Start-QuayPeer([string]$Role, [int]$Port = 0, [int]$Game = -1) {
    $child = [Diagnostics.Process]::new()
    $start = $child.StartInfo
    $start.FileName = $program
    $start.WorkingDirectory = $root
    $start.Arguments = "$Role $Port"
    if ($Game -ge 0) { $start.Arguments += " $Game" }
    $start.CreateNoWindow = $true
    $start.UseShellExecute = $false
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $start.StandardOutputEncoding = [Text.Encoding]::UTF8
    $start.StandardErrorEncoding = [Text.Encoding]::UTF8
    [void]$child.Start()
    $children.Add($child)
    return $child
}

function Read-QuaySignal([Diagnostics.Process]$Child) {
    $line = $Child.StandardOutput.ReadLineAsync()
    if (!$line.Wait(7000)) { throw "No response from $($Child.StartInfo.Arguments)" }
    if (!$line.Result) {
        throw "$($Child.StartInfo.Arguments) stopped early. $($Child.StandardError.ReadToEnd())"
    }
    return $line.Result
}

function Assert-QuayExit([Diagnostics.Process]$Child) {
    if (!$Child.WaitForExit(14000)) { throw "Timeout for $($Child.StartInfo.Arguments)" }
    if ($Child.ExitCode -ne 0) {
        throw "$($Child.StartInfo.Arguments) exited $($Child.ExitCode). $($Child.StandardError.ReadToEnd())"
    }
}

Push-Location -LiteralPath $root
try {
    if ($compile) {
        [void][IO.Directory]::CreateDirectory((Join-Path $root 'build'))
        & $Compiler tests/quay/network.flex -o $program
        if ($LASTEXITCODE -ne 0) { throw 'Failed to compile network test' }
    }

    $server = Start-QuayPeer 'host'
    $port = [int](Read-QuaySignal $server)
    Assert-QuayExit (Start-QuayPeer 'wrong' $port)
    $west = Start-QuayPeer 'west' $port
    if ((Read-QuaySignal $west) -ne 'joined') { throw 'Lobby not ready' }
    $east = Start-QuayPeer 'east' $port
    Assert-QuayExit $server
    Assert-QuayExit $west
    Assert-QuayExit $east
    Write-Output 'Loopback join, incorrect code, two clients, input replication and host disconnect passed'

    $server = Start-QuayPeer 'duel'
    $port = [int](Read-QuaySignal $server)
    $player = Start-QuayPeer 'duelist' $port
    if ((Read-QuaySignal $player) -ne 'joined') { throw 'Duel not ready' }
    Assert-QuayExit (Start-QuayPeer 'full' $port)
    Assert-QuayExit $server
    Assert-QuayExit $player
    Write-Output 'Duel capacity and full-room rejection passed'

    $modes = @('team deathmatch', 'sites', 'rescue', 'aim')
    for ($game = 0; $game -lt $modes.Count; $game++) {
        $server = Start-QuayPeer 'coop' 0 $game
        $port = [int](Read-QuaySignal $server)
        $west = Start-QuayPeer 'ally' $port $game
        if ((Read-QuaySignal $west) -ne 'joined') { throw 'First ally missing' }
        $east = Start-QuayPeer 'leaver' $port $game
        if ((Read-QuaySignal $east) -ne 'joined') { throw 'Second ally missing' }
        Assert-QuayExit (Start-QuayPeer 'full' $port)
        Assert-QuayExit $east
        if ((Read-QuaySignal $west) -ne 'refilled') { throw 'Missing bot replacement' }
        $substitute = Start-QuayPeer 'substitute' $port $game
        if ((Read-QuaySignal $substitute) -ne 'joined') { throw 'Live substitute missing' }
        Assert-QuayExit $server
        Assert-QuayExit $west
        Assert-QuayExit $substitute
        Write-Output "Co-op $($modes[$game]) settings, 3v3, bot movement and live substitution passed"

        # Non-default fields and asymmetric teams. The first client takes
        # an empty seat even when a lower-numbered seat contains a bot.
        $server = Start-QuayPeer 'custom' 0 $game
        $port = [int](Read-QuaySignal $server)
        Assert-QuayExit (Start-QuayPeer 'wrong' $port)
        $first = Start-QuayPeer 'first' $port $game
        if ((Read-QuaySignal $first) -ne 'joined') { throw 'Empty co-op seat missing' }
        $second = Start-QuayPeer 'second' $port $game
        if ((Read-QuaySignal $second) -ne 'joined') { throw 'Second co-op seat missing' }
        Assert-QuayExit (Start-QuayPeer 'full' $port)
        Assert-QuayExit $second
        Assert-QuayExit $first
        Assert-QuayExit $server
        Write-Output "Co-op $($modes[$game]) custom field, bot limits, seat order and disconnects passed"
    }
} finally {
    foreach ($child in $children) {
        if (!$child.HasExited) { $child.Kill(); $child.WaitForExit() }
        $child.Dispose()
    }
    if ($compile -and (Test-Path -LiteralPath $program)) { Remove-Item -LiteralPath $program }
    Pop-Location
}
