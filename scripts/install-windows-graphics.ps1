# Install the x64 SDL runtime beside Flexscript executables in build/.
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$build = Join-Path (Split-Path -Parent $PSScriptRoot) 'build'
$cache = Join-Path $build 'windows'
$stage = Join-Path $cache ([guid]::NewGuid().ToString('N'))
$packages = @(
    @{
        Url = 'https://github.com/libsdl-org/SDL/releases/download/release-2.32.10/SDL2-2.32.10-win32-x64.zip'
        Sha256 = '6CF9706EEFD0A4A06DC764007934D428AFAF029FABDD408A9E646048C91E18FB'
        Files = @{ 'SDL2.dll' = 'SDL2.dll'; 'README-SDL.txt' = 'README-SDL.txt' }
    }
    @{
        Url = 'https://github.com/libsdl-org/SDL_ttf/releases/download/release-2.24.0/SDL2_ttf-2.24.0-win32-x64.zip'
        Sha256 = '8D72240AAFC783D37D6CF960B1A2138E6CA4EB0C1B5B9A9E71EA299D1EF27EF9'
        Files = @{ 'SDL2_ttf.dll' = 'SDL2_ttf.dll'; 'README.txt' = 'README-SDL2_ttf.txt' }
    }
)

$temporary = @()
$install = @{}
[void][IO.Directory]::CreateDirectory($stage)
try {
    foreach ($package in $packages) {
        $name = [IO.Path]::GetFileName($package.Url)
        $cached = Join-Path $cache $name
        $path = $cached
        if (!(Test-Path -LiteralPath $cached)) {
            $path = Join-Path $stage $name
            $temporary += $path
            Write-Host "Downloading $name"
            Invoke-WebRequest -UseBasicParsing -Uri $package.Url -OutFile $path
        }

        # Keep the archive open from verification through extraction.
        $stream = [IO.File]::OpenRead($path)
        try {
            if ((Get-FileHash -Algorithm SHA256 -InputStream $stream).Hash -ne $package.Sha256) {
                throw "SHA256 mismatch for $path. Check the archive and remove it before retrying."
            }
            $stream.Position = 0
            $zip = [IO.Compression.ZipArchive]::new($stream, [IO.Compression.ZipArchiveMode]::Read)
            try {
                foreach ($entry in $package.Files.Keys) {
                    $source = Join-Path $stage $package.Files[$entry]
                    $temporary += $source
                    [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry($entry), $source, $false)
                    $target = Join-Path $build $package.Files[$entry]
                    if (Test-Path -LiteralPath $target) {
                        if ((Get-FileHash -LiteralPath $source).Hash -ne (Get-FileHash -LiteralPath $target).Hash) {
                            throw "Refusing to overwrite $target. Move the existing file before retrying."
                        }
                    } else { $install[$source] = $target }
                }
            } finally { $zip.Dispose() }
        } finally { $stream.Dispose() }
        if ($path -ne $cached) { [IO.File]::Move($path, $cached) }
    }

    # Check both packages for conflicts before installing any files.
    foreach ($source in $install.Keys) {
        [IO.File]::Move($source, $install[$source])
    }
    Write-Host "SDL2 and SDL2_ttf are ready in $build"
} finally {
    foreach ($path in $temporary) { [IO.File]::Delete($path) }
    [IO.Directory]::Delete($stage)
}
