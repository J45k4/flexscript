# Run from a Windows checkout with a native compiler. No external PE reader required.
param([string]$Compiler, [switch]$Graphics, [switch]$OpenGL, [switch]$Rays)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$root = (Get-Item -LiteralPath "$PSScriptRoot\..").FullName
if (!$Compiler) { $Compiler = Join-Path $root 'build\flexscript.exe' }
$Compiler = (Get-Item -LiteralPath $Compiler).FullName
$utf8 = [Text.UTF8Encoding]::new($false)

function Invoke-TestProcess {
    param([string]$Program, [string[]]$Arguments, [int]$Status = 0,
          [string]$Expected = '', [string]$Diagnostic = '', [string]$Stdin = '',
          [int]$TimeoutMs = 30000, [string]$ExpectedPattern = '')
    $process = [Diagnostics.Process]::new()
    try {
        $start = $process.StartInfo
        $start.FileName = $Program
        $start.WorkingDirectory = $root
        # All test arguments are plain strings without embedded quotes or trailing slashes.
        $start.Arguments = ($Arguments | ForEach-Object { '"' + $_ + '"' }) -join ' '
        $start.UseShellExecute = $false
        $start.RedirectStandardInput = $true
        $start.RedirectStandardOutput = $true
        $start.RedirectStandardError = $true
        $start.StandardOutputEncoding = $utf8
        $start.StandardErrorEncoding = $utf8
        [void]$process.Start()
        $stdout = $process.StandardOutput.ReadToEndAsync()
        $stderr = $process.StandardError.ReadToEndAsync()
        if ($Stdin) {
            $inputBytes = $utf8.GetBytes($Stdin)
            $process.StandardInput.BaseStream.Write($inputBytes, 0, $inputBytes.Length)
        }
        $process.StandardInput.Close()
        if (!$process.WaitForExit($TimeoutMs)) {
            $process.Kill()
            $process.WaitForExit()
            throw "Timed out running $Program $Arguments"
        }
        $matchesOutput = $stdout.Result -ceq $Expected
        if ($ExpectedPattern) {
            # The renderer reports per-frame timings and a final check count.
            $matchesOutput = $stdout.Result -cmatch $ExpectedPattern
            $Expected = $ExpectedPattern
        }
        if ($process.ExitCode -ne $Status -or !$matchesOutput) {
            throw "$Program $Arguments exited $($process.ExitCode), expected $Status. Output '$($stdout.Result)' expected '$Expected'. $($stderr.Result)"
        }
        if ($ExpectedPattern) { Write-Output $Matches[0].TrimEnd() }
        if ($Diagnostic -and !$stderr.Result.Contains($Diagnostic)) {
            throw "Expected '$Diagnostic' for $Arguments, got '$($stderr.Result)'"
        }
    } finally {
        $process.Dispose()
    }
}

function Assert-WindowsImage([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $pe = [BitConverter]::ToUInt32($bytes, 60)
    $optional = $pe + 24
    if ([BitConverter]::ToUInt16($bytes, 0) -ne 0x5a4d -or
        [BitConverter]::ToUInt32($bytes, $pe) -ne 0x4550 -or
        [BitConverter]::ToUInt16($bytes, $pe + 4) -ne 0x8664 -or
        [BitConverter]::ToUInt16($bytes, $optional) -ne 0x20b -or
        [BitConverter]::ToUInt16($bytes, $optional + 68) -ne 3) {
        throw "Expected an AMD64 PE32+ console executable in $Path"
    }
    $flags = [BitConverter]::ToUInt16($bytes, $optional + 70)
    if (($flags -band 0x140) -ne 0x140) { throw "Missing ASLR or NX flag in $Path" }
    $entry = [BitConverter]::ToUInt32($bytes, $optional + 16)
    $count = [BitConverter]::ToUInt16($bytes, $pe + 6)
    $section = $optional + [BitConverter]::ToUInt16($bytes, $pe + 20)
    $code = $false
    $data = $false
    for ($i = 0; $i -lt $count; $i++) {
        $size = [BitConverter]::ToUInt32($bytes, $section + 8)
        $rva = [BitConverter]::ToUInt32($bytes, $section + 12)
        $permissions = $bytes[$section + 39] -band 0xe0
        if (($permissions -band 0xa0) -eq 0xa0) { throw "Writable executable section in $Path" }
        if ($permissions -eq 0x60 -and $entry -ge $rva -and $entry -lt ($rva + $size)) { $code = $true }
        if ($permissions -eq 0xc0 -and $size -gt 0) { $data = $true }
        $section += 40
    }
    if (!$code -or !$data) { throw "Expected an RX entry point and separate RW data in $Path" }
}

# Keep the script ASCII for Windows PowerShell, but exercise Unicode in both paths and argv.
$word = "p$([char]0xe4)iv$([char]0xe4) $([char]0x96ea)"
$temp = Join-Path ([IO.Path]::GetTempPath()) "flexscript $word $([guid]::NewGuid())"
[void](New-Item -ItemType Directory -Path $temp)
try {
    $target = @('--target', 'windows-x86_64')
    $hello = Join-Path $temp 'hello.exe'
    Invoke-TestProcess $Compiler ($target + @('examples/hello.flex', '-o', $hello))
    Assert-WindowsImage $hello
    Invoke-TestProcess $hello @() 0 "Hello from native Flexscript!`n"

    # Host path syntax still applies when the output targets Linux.
    $linux = Join-Path $temp 'linux.exe'
    Invoke-TestProcess $Compiler @('--target', 'linux-x86_64', 'examples\imports\main.flex', '-o', $linux)
    $elf = [IO.File]::ReadAllBytes($linux)
    if ([BitConverter]::ToString($elf,0,7) -ne '7F-45-4C-46-02-01-01' -or
        [BitConverter]::ToUInt16($elf,18) -ne 62) {
        throw 'Expected an x86-64 ELF from the Windows host'
    }

    $imports = Join-Path $temp 'imports.exe'
    Invoke-TestProcess $Compiler @('examples\imports\main.flex', '-o', $imports)
    Assert-WindowsImage $imports
    Invoke-TestProcess $imports @() 0 "Hello from imported Flexscript!`n"

    $source = Join-Path $temp 'program.flex'
    $program = Join-Path $temp 'program.exe'
    # Reuse the language corpus, including successful programs returning 1.
    $cases = [IO.File]::ReadAllText((Join-Path $root 'tests/cases.json'), $utf8) | ConvertFrom-Json
    foreach ($case in $cases.valid) {
        Invoke-TestProcess $Compiler @("tests/$($case.source)", '-o', $program)
        $params = @($case.args | ForEach-Object { $_.Replace('{work}', $temp) })
        Invoke-TestProcess $program $params $case.exit $case.stdout
        if ($case.PSObject.Properties['file_content']) {
            if ([IO.File]::ReadAllText((Join-Path $temp 'file.txt')) -cne $case.file_content) {
                throw "Incorrect file contents for $($case.source)"
            }
        }
    }
    foreach ($case in $cases.invalid) {
        Invoke-TestProcess $Compiler @("tests/$($case.source)", '-o', $program) 1 '' $case.error
    }
    Write-Output "Passed $($cases.valid.Count) valid and $($cases.invalid.Count) invalid Flexscript cases."

    $fixture = @'
global calls = 0;
fn callback(a,b,c,d,e,f) { return a + 2*b + 3*c + 4*d + 5*e + 6*f; }
fn sum(n) {
    calls = calls + 1;
    if !n { return 0; }
    return n + sum(n - 1);
}
fn main(argc, argv) {
    if argc != 3 || load64(argv + 24) != 0 { return 2; }
    let arg = load64(argv + 8);
    let n = 0;
    while load8(arg + n) { n = n + 1; }
    if syscall(1, 1, arg, n, 0, 0, 0) != n { return 3; }
    if load8(load64(argv + 16)) != 90 { return 4; }
    let p = alloc(4096);
    if p <= 0 || load64(p) != 0 { return 5; }
    store64(p, sum(8));
    if load64(p) != 36 || calls != 9 { return 6; }
    let dll = ffi_open("kernel32.dll");
    if !dll { return 7; }
    let pid = ffi_symbol(dll, "GetCurrentProcessId");
    if !pid || !ffi_call_u32(pid, 0, 0, 0, 0, 0, 0) { return 8; }
    // Arguments five and six must reach the Win64 stack slots.
    let wide = ffi_symbol(dll, "MultiByteToWideChar");
    if !wide || ffi_call_i32(wide, 65001, 0, "OK", -1, p, 16) != 3 { return 9; }
    if load64(p) != 0x004b004f { return 10; }
    if ffi_call(native_callback(callback),1,2,3,4,5,6) != 91 { return 11; }
    if syscall(0,0,p,2,0,0,0) != 2 || load8(p) != 65 || load8(p+1) != 66 { return 12; }
    if syscall(11,p,4096,0,0,0,0) != 0 || alloc(0) >= 0 { return 13; }
    if syscall(99999,0,0,0,0,0,0) != -38 { return 14; }
    return 42;
}
'@
    [IO.File]::WriteAllText($source, $fixture, $utf8)
    foreach ($pipeline in 'ir','direct','legacy-ir') {
        Invoke-TestProcess $Compiler @('--native-pipeline', $pipeline, $source, '-o', $program)
        Invoke-TestProcess $program @($word, 'Z') 42 $word -Stdin 'AB'
        foreach ($test in 'thread/windows', 'windows/net', 'windows/net-dns', 'windows/net-ssh', 'windows/http') {
            Write-Output "Running tests/$test.flex ($pipeline)"
            Invoke-TestProcess $Compiler @('--native-pipeline', $pipeline, "tests/$test.flex", '-o', $program)
            Invoke-TestProcess $program @()
        }
    }
    foreach ($test in 'tests/linux-cxx/threads', 'examples/thread/counter', 'examples/thread/parallel-fill', 'tests/windows/trust') {
        Write-Output "Running $test.flex"
        Invoke-TestProcess $Compiler @("$test.flex", '-o', $program)
        Invoke-TestProcess $program @()
    }
    Write-Output 'Passed thread, TCP, UDP, DNS, HTTP and certificate store tests.'

    # This offscreen test also runs on headless CI before copying any SDL DLLs.
    $rayArgs = @()
    if ($Rays) { $rayArgs += '--rays' }
    Invoke-TestProcess $Compiler @('tests/windows/rays.flex', '-o', $program)
    Invoke-TestProcess $program $rayArgs 0 "Windows automatic rendering passed`n" -TimeoutMs 120000
    if ($Rays) { Write-Output 'Passed Vulkan ray queries and path tracing.' }
    else { Write-Output 'Passed automatic preview and photo selection.' }

    $sdl = Join-Path $root 'build\SDL2.dll'
    $ttf = Join-Path $root 'build\SDL2_ttf.dll'
    if ($Graphics -or $OpenGL -or ((Test-Path -LiteralPath $sdl) -and (Test-Path -LiteralPath $ttf))) {
        Copy-Item -LiteralPath $sdl,$ttf -Destination $temp
        $guiArgs = @('--fonts')
        $png = Join-Path $temp 'frame.png'
        $engineArgs = @($png)
        if ($OpenGL) { $guiArgs += '--gl'; $engineArgs += '--gl' }
        Invoke-TestProcess $Compiler @('tests/windows/gui.flex', '-o', $program)
        Invoke-TestProcess $program $guiArgs 0 "Windows GUI passed`n"
        if (!$env:SDL_VIDEODRIVER -or $env:SDL_VIDEODRIVER -eq 'windows') {
            Invoke-TestProcess $Compiler @('tests/windows/move.flex', '-o', $program)
            Invoke-TestProcess $program @()
            Write-Output 'Passed live window move and resize tests on a private desktop.'
        }
        Invoke-TestProcess $Compiler @('tests/windows/engine.flex', '-o', $program)
        Invoke-TestProcess $program $engineArgs 0 "Windows engine passed`n"
        if ([BitConverter]::ToString([IO.File]::ReadAllBytes($png),0,8) -ne '89-50-4E-47-0D-0A-1A-0A') {
            throw 'Invalid PNG from engine_capture'
        }
        Write-Output 'Passed SDL window, input, fonts, canvas and 3D rendering tests.'
    } else {
        Write-Output 'Skipping graphics. Run scripts\install-windows-graphics.ps1 to enable SDL tests.'
    }

    if ($Rays -or $OpenGL) {
        # Test presentation and ray queries independently or together.
        $rendererArgs = @()
        if ($Rays) { $rendererArgs += '--rays' }
        if ($OpenGL) { $rendererArgs += @('--gpu', '--window') }
        Invoke-TestProcess $Compiler @('tests/render/engine.flex', '-o', $program)
        Invoke-TestProcess $program $rendererArgs -TimeoutMs 180000 -ExpectedPattern 'retained renderer: [1-9][0-9]* checks passed\r?\n\z'
    }

    $shadow = Join-Path $temp 'shadow.flex'
    [IO.File]::WriteAllText($shadow, 'fn ffi_open(x){return x+1;} fn main(){return ffi_open(41);}', $utf8)
    Invoke-TestProcess $Compiler @('--native-link', 'all', $shadow, '-o', $program)
    Invoke-TestProcess $program @() 42

    $bad = Join-Path $temp 'bad.flex'
    [IO.File]::WriteAllText($bad, 'fn main() { return missing(); }', $utf8)
    $before = [IO.File]::ReadAllBytes($hello)
    Invoke-TestProcess $Compiler @($bad, '-o', $hello) 1 '' 'undefined function'
    Invoke-TestProcess $Compiler ($target + @('--native-safety', 'checked', $source, '-o', $hello)) 1 '' 'checked native safety'
    if (![Linq.Enumerable]::SequenceEqual($before, [IO.File]::ReadAllBytes($hello))) {
        throw 'A rejected compilation changed an existing output'
    }
    # A different spelling of the source must still be rejected before truncation.
    Invoke-TestProcess $Compiler ($target + @($source, '-o', "$temp\.\program.flex")) 1 '' 'same file'
    if ([IO.File]::ReadAllText($source) -cne $fixture) { throw 'Output alias damaged the source' }
    Write-Output 'Windows x86-64 native tests passed.'
} finally {
    $path = (Resolve-Path -LiteralPath $temp).ProviderPath
    if ([IO.Path]::GetDirectoryName($path) -eq (Get-Item -LiteralPath ([IO.Path]::GetTempPath())).FullName.TrimEnd('\')) {
        Remove-Item -LiteralPath $path -Recurse -Force
    }
}
