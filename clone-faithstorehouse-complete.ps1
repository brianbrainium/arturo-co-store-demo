$BaseUrl = 'https://faithstorehouse.com/'
$OutputDir = Join-Path (Get-Location) 'faithstorehouse-complete'
$MaxDepth = 6
$MaxFiles = 10000

$BaseUri = [Uri]$BaseUrl
$SiteHost = $BaseUri.Host

if (Test-Path $OutputDir) { Remove-Item -Recurse -Force $OutputDir }
New-Item -ItemType Directory -Path $OutputDir | Out-Null

$Web = New-Object System.Net.WebClient
$Web.Headers['User-Agent'] = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36'
$Web.Headers['Accept'] = '*/*'

[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

function To-CanonicalUrl {
    param([Uri]$Base,[string]$Raw)

    if ([string]::IsNullOrWhiteSpace($Raw)) { return $null }
    if ($Raw -match '^\s*(#|javascript:|mailto:|tel:|data:)') { return $null }

    try {
        $u = New-Object Uri($Base, $Raw)
    }
    catch {
        return $null
    }

    if ($u.Host -ne $SiteHost) { return $null }
    if ($u.AbsolutePath -match '/wp-admin/|/wp-login.php|/xmlrpc.php') { return $null }

    $path = $u.AbsolutePath
    $ext  = [System.IO.Path]::GetExtension($path)

    if ($path -eq '' -or $path -eq '/') {
        return ($u.Scheme + '://' + $u.Host + '/')
    }

    $basePart = $u.GetLeftPart([UriPartial]::Path)
    if ($basePart.Length -gt 1) { $basePart = $basePart.TrimEnd('/') }

    if ([string]::IsNullOrWhiteSpace($ext) -and $u.Query) {
        return ($basePart + $u.Query)
    }

    return $basePart
}

function To-LocalPath {
    param([string]$Url)

    $u = [Uri]$Url
    $path = $u.AbsolutePath.TrimStart('/')

    if ([string]::IsNullOrEmpty($path) -or $path -eq '/') {
        $path = 'index.html'
    }
    else {
        $ext = [System.IO.Path]::GetExtension($path)
        if ($path.EndsWith('/')) {
            $path = $path.TrimEnd('/') + '/index.html'
        }
        elseif ([string]::IsNullOrWhiteSpace($ext)) {
            if ($u.Query) {
                $querySafe = ($u.Query.TrimStart('?') -replace '[^A-Za-z0-9._-]+', '_')
                if ($querySafe.Length -gt 120) { $querySafe = $querySafe.Substring(0,120) }
                $path = $path + '_q_' + $querySafe + '.html'
            }
            else {
                $path += '.html'
            }
        }
    }

    return Join-Path (Join-Path $OutputDir $u.Host) ($path -replace '/', '\\')
}

function ShouldPersist {
    param([string]$Url)

    try { $u = [Uri]$Url } catch { return $false }
    if ($u.Host -ne $SiteHost) { return $false }

    $ext = [System.IO.Path]::GetExtension($u.AbsolutePath).ToLowerInvariant()
    if ([string]::IsNullOrWhiteSpace($ext)) { return $true }

    $allowed = '.html','.htm','.php','.css','.js','.png','.jpg','.jpeg','.gif','.webp','.svg','.woff','.woff2','.ttf','.eot','.ico','.json','.xml','.pdf','.mp4','.mp3','.map','.txt','.css','.json'
    return $allowed -contains $ext
}

function Enqueue {
    param(
        [System.Collections.Generic.Queue[object]]$Queue,
        [hashtable]$Queued,
        [hashtable]$Visited,
        [string]$Url,
        [int]$Depth
    )

    if ([string]::IsNullOrWhiteSpace($Url)) { return }
    if ($Queued.ContainsKey($Url) -or $Visited.ContainsKey($Url)) { return }
    $Queued[$Url] = $true
    $Queue.Enqueue([PSCustomObject]@{ Url = $Url; Depth = $Depth })
}

$queue = [System.Collections.Generic.Queue[object]]::new()
$visited = @{}
$queued = @{}

$seeds = @(
    'https://faithstorehouse.com/',
    'https://faithstorehouse.com/robots.txt',
    'https://faithstorehouse.com/sitemap_index.xml',
    'https://faithstorehouse.com/wp-sitemap.xml'
)

foreach ($seed in $seeds) {
    $c = To-CanonicalUrl -Base $BaseUri -Raw $seed
    if ($c) { $queued[$c] = $true; $queue.Enqueue([PSCustomObject]@{ Url = $c; Depth = 0 }) }
}

$attrPattern = '(?is)(?:href|src|action|poster|data-src|srcset)\s*=\s*"(?<u>[^" ]+)"'
$cssPattern  = '(?i)url\(\s*"?(?<u>[^"\x27\)\s]+)"?\s*\)'
$xmlLocPattern = '(?is)<loc>([^<]+)</loc>'

while ($queue.Count -gt 0) {
    if ($visited.Count -ge $MaxFiles) { break }

    $item = $queue.Dequeue()
    $url = $item.Url
    $depth = [int]$item.Depth

    if ($visited.ContainsKey($url)) { continue }
    $visited[$url] = $true

    if (-not (ShouldPersist -Url $url)) { continue }

    try {
        $bytes = $Web.DownloadData($url)
    }
    catch {
        continue
    }

    if (-not $bytes -or $bytes.Length -eq 0) { continue }

    $contentType = $Web.ResponseHeaders['Content-Type']
    $uri = [Uri]$url

    $localPath = To-LocalPath -Url $url
    $localDir = Split-Path $localPath -Parent
    if (-not (Test-Path $localDir)) { New-Item -ItemType Directory -Path $localDir -Force | Out-Null }
    [System.IO.File]::WriteAllBytes($localPath, $bytes)

    if ($depth -ge $MaxDepth) { continue }

    $ext = [System.IO.Path]::GetExtension($uri.AbsolutePath).ToLowerInvariant()
    $isText = $false
    if ($contentType -like 'text/*' -or $contentType -like 'application/json' -or $contentType -like 'application/xml' -or $contentType -like 'application/javascript' -or $contentType -like 'application/xhtml+xml') {
        $isText = $true
    }
    elseif ($ext -in '.html','.htm','.js','.css','.xml','.json','.txt') {
        $isText = $true
    }

    if (-not $isText) { continue }

    try {
        $text = [Text.Encoding]::UTF8.GetString($bytes)
    }
    catch {
        continue
    }

    if ($contentType -like 'text/xml' -or $ext -eq '.xml') {
        foreach ($m in [regex]::Matches($text, $xmlLocPattern)) {
            $n = To-CanonicalUrl -Base $uri -Raw $m.Groups[1].Value.Trim()
            if ($n -and (ShouldPersist -Url $n)) {
                Enqueue -Queue $queue -Visited $visited -Queued $queued -Url $n -Depth ($depth + 1)
            }
        }
        continue
    }

    foreach ($m in [regex]::Matches($text, $attrPattern)) {
        $n = To-CanonicalUrl -Base $uri -Raw $m.Groups['u'].Value
        if ($n -and (ShouldPersist -Url $n)) {
            Enqueue -Queue $queue -Visited $visited -Queued $queued -Url $n -Depth ($depth + 1)
        }
    }

    if ($ext -eq '.css') {
        foreach ($m in [regex]::Matches($text, $cssPattern)) {
            $n = To-CanonicalUrl -Base $uri -Raw $m.Groups['u'].Value
            if ($n -and (ShouldPersist -Url $n)) {
                Enqueue -Queue $queue -Visited $visited -Queued $queued -Url $n -Depth ($depth + 1)
            }
        }
    }
}

Write-Output ('Downloaded files: ' + $visited.Count)
Write-Output ('Output dir: ' + $OutputDir)
