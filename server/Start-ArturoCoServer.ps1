param(
  [int]$Port = 8787,
  [string]$ConfigPath = "",
  [switch]$ValidateOnly
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

Add-Type -AssemblyName System.Web
Add-Type -AssemblyName System.Web.Extensions

$script:RootPath = Split-Path -Parent $PSScriptRoot
$script:Mutex = New-Object System.Threading.Mutex($false, "Global\ArturoCoProvisioningState")

function Merge-Hashtable {
  param(
    [hashtable]$Base,
    [hashtable]$Override
  )

  foreach ($key in $Override.Keys) {
    $Base[$key] = $Override[$key]
  }

  return $Base
}

function ConvertTo-NativeObject {
  param(
    [Parameter(ValueFromPipeline = $true)]
    [object]$InputObject
  )

  if ($null -eq $InputObject) {
    return $null
  }

  if ($InputObject -is [System.Collections.IDictionary]) {
    $result = @{}

    foreach ($key in $InputObject.Keys) {
      $result[$key] = ConvertTo-NativeObject -InputObject $InputObject[$key]
    }

    return $result
  }

  if (($InputObject -is [System.Collections.IEnumerable]) -and -not ($InputObject -is [string])) {
    $items = @()

    foreach ($item in $InputObject) {
      $items += ConvertTo-NativeObject -InputObject $item
    }

    return $items
  }

  $properties = @($InputObject.PSObject.Properties)

  if ($InputObject -is [psobject] -and $properties.Count -gt 0) {
    $result = @{}

    foreach ($property in $properties) {
      $result[$property.Name] = ConvertTo-NativeObject -InputObject $property.Value
    }

    return $result
  }

  return $InputObject
}

function Get-ServerConfig {
  param(
    [int]$PortValue,
    [string]$ConfigFilePath
  )

  $config = @{
    DemoMode = $true
    PublicBaseUrl = "http://127.0.0.1:$PortValue"
    PlatformBaseDomain = "arturoco.com"
    LocalStoreBasePath = "/stores"
    DataFile = Join-Path $script:RootPath "data\store-drafts.json"
    WordPressProvisioningEndpoint = ""
    WordPressSharedSecret = ""
    WordPressTimeoutSeconds = 30
    StorePreviewDomainFormat = "{0}.arturoco.com"
  }

  if ($ConfigFilePath -and (Test-Path $ConfigFilePath)) {
    $override = Get-Content -Path $ConfigFilePath -Raw | ConvertFrom-Json | ConvertTo-NativeObject
    $config = Merge-Hashtable -Base $config -Override $override
  }

  $config.DataFile = [System.IO.Path]::GetFullPath($config.DataFile)
  return $config
}

$script:Config = Get-ServerConfig -PortValue $Port -ConfigFilePath $ConfigPath

function Ensure-Array {
  param(
    [object]$Value
  )

  if ($null -eq $Value) {
    return @()
  }

  if ($Value -is [psobject] -and @($Value.PSObject.Properties).Count -eq 0) {
    return @()
  }

  if (($Value -is [System.Collections.IEnumerable]) -and -not ($Value -is [string]) -and -not ($Value -is [hashtable])) {
    $items = @()

    foreach ($item in $Value) {
      $items += $item
    }

    return $items
  }

  return @($Value)
}

function ConvertTo-JsonText {
  param(
    [object]$Payload
  )

  $serializer = New-Object System.Web.Script.Serialization.JavaScriptSerializer
  $serializer.MaxJsonLength = 67108864
  return $serializer.Serialize((ConvertTo-NativeObject -InputObject $Payload))
}

function Ensure-DataStore {
  $dataDirectory = Split-Path -Parent $script:Config.DataFile

  if (-not (Test-Path $dataDirectory)) {
    New-Item -ItemType Directory -Path $dataDirectory -Force | Out-Null
  }

  if (-not (Test-Path $script:Config.DataFile)) {
    $initial = @{
      version = 1
      stores = @()
    }

    $initial | ConvertTo-Json -Depth 8 | Set-Content -Path $script:Config.DataFile -Encoding UTF8
  }
}

function Invoke-WithStateLock {
  param(
    [scriptblock]$ScriptBlock
  )

  $null = $script:Mutex.WaitOne()

  try {
    & $ScriptBlock
  } finally {
    $script:Mutex.ReleaseMutex() | Out-Null
  }
}

function Read-State {
  $raw = Get-Content -Path $script:Config.DataFile -Raw

  if (-not $raw.Trim()) {
    return @{
      version = 1
      stores = @()
    }
  }

  $state = $raw | ConvertFrom-Json | ConvertTo-NativeObject
  $state.stores = Ensure-Array -Value $state.stores

  foreach ($store in $state.stores) {
    if ($null -eq $store) {
      continue
    }

    $store.idempotencyKeys = Ensure-Array -Value (Get-ValueOrDefault -Container $store -Key "idempotencyKeys" -DefaultValue @())

    if ($store.ContainsKey("onboarding")) {
      $store.onboarding.completedSteps = Ensure-Array -Value (Get-ValueOrDefault -Container $store.onboarding -Key "completedSteps" -DefaultValue @())
      $store.onboarding.steps = Ensure-Array -Value (Get-ValueOrDefault -Container $store.onboarding -Key "steps" -DefaultValue @())
    }
  }

  return $state
}

function Write-State {
  param(
    [hashtable]$State
  )

  $stores = @()

  foreach ($store in (Ensure-Array -Value $State.stores)) {
    $store.idempotencyKeys = Ensure-Array -Value $store.idempotencyKeys
    $store.onboarding.completedSteps = Ensure-Array -Value $store.onboarding.completedSteps
    $store.onboarding.steps = Ensure-Array -Value $store.onboarding.steps
    $stores += $store
  }

  $payload = @{
    version = if ($State.ContainsKey("version")) { $State.version } else { 1 }
    stores = $stores
  }

  $payload | ConvertTo-Json -Depth 12 | Set-Content -Path $script:Config.DataFile -Encoding UTF8
}

function Get-StoreRecord {
  param(
    [string]$StoreId
  )

  return Invoke-WithStateLock {
    $state = Read-State
    return $state.stores | Where-Object { $_.storeId -eq $StoreId } | Select-Object -First 1
  }
}

function Get-StoreRecordBySlug {
  param(
    [string]$SiteSlug
  )

  return Invoke-WithStateLock {
    $state = Read-State
    return $state.stores | Where-Object { $_.siteSlug -eq $SiteSlug } | Select-Object -First 1
  }
}

function Normalize-Slug {
  param(
    [string]$Value
  )

  $normalized = $Value.ToLowerInvariant()
  $normalized = [regex]::Replace($normalized, "[^a-z0-9]+", "-").Trim("-")

  if ([string]::IsNullOrWhiteSpace($normalized)) {
    return "store"
  }

  return $normalized.Substring(0, [Math]::Min($normalized.Length, 42))
}

function New-StoreId {
  return [guid]::NewGuid().ToString("N")
}

function New-OneTimeToken {
  $bytes = New-Object byte[] 24
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
  return [Convert]::ToBase64String($bytes).TrimEnd("=").Replace("+", "-").Replace("/", "_")
}

function Get-ValueOrDefault {
  param(
    [object]$Container,
    [string]$Key,
    [object]$DefaultValue = ""
  )

  if ($null -eq $Container) {
    return $DefaultValue
  }

  if ($Container -is [hashtable]) {
    if ($Container.ContainsKey($Key)) {
      return $Container[$Key]
    }

    return $DefaultValue
  }

  if ($Container -is [System.Collections.Specialized.NameValueCollection]) {
    $value = $Container[$Key]

    if ($null -ne $value) {
      return $value
    }

    return $DefaultValue
  }

  if ($Container.PSObject.Properties.Name -contains $Key) {
    return $Container.$Key
  }

  return $DefaultValue
}

function Get-OnboardingSteps {
  return @(
    @{ id = "confirm-brand"; label = "Confirm brand" }
    @{ id = "customize-theme"; label = "Choose colors and logo" }
    @{ id = "select-catalog"; label = "Select catalog" }
    @{ id = "set-support"; label = "Set support details" }
    @{ id = "review-store"; label = "Review store" }
    @{ id = "publish"; label = "Publish store" }
  )
}

function Get-SeedCatalog {
  $catalogPath = Join-Path $script:RootPath "wordpress-plugin\arturo-provisioning-network\seed-catalog.json"

  if (-not (Test-Path $catalogPath)) {
    return @(
      @{ name = "Signature Tee"; category = "Apparel"; price = 28; description = "Local Arturo Co demo product." }
      @{ name = "Studio Hoodie"; category = "Apparel"; price = 54; description = "Local Arturo Co demo product." }
      @{ name = "Community Mug"; category = "Accessories"; price = 18; description = "Local Arturo Co demo product." }
    )
  }

  $catalog = Get-Content -Path $catalogPath -Raw | ConvertFrom-Json | ConvertTo-NativeObject
  return Ensure-Array -Value (Get-ValueOrDefault -Container $catalog -Key "products" -DefaultValue @())
}

function ConvertTo-PublicStoreRecord {
  param(
    [hashtable]$Store,
    [bool]$IncludeOnboarding = $false,
    [bool]$IncludeCatalog = $false
  )

  $record = @{
    storeId = $Store.storeId
    storeName = $Store.storeName
    siteSlug = $Store.siteSlug
    siteUrl = $Store.siteUrl
    onboardingUrl = $Store.onboardingUrl
    status = $Store.status
    ownerEmail = $Store.ownerEmail
    createdAt = $Store.createdAt
    wpSiteId = $Store.wpSiteId
    wpUserId = $Store.wpUserId
  }

  if ($IncludeOnboarding) {
    $record.onboarding = @{
      currentStep = $Store.onboarding.currentStep
      completedSteps = Ensure-Array -Value $Store.onboarding.completedSteps
      steps = Ensure-Array -Value $Store.onboarding.steps
    }
    $record.store = $Store.store
  }

  if ($IncludeCatalog) {
    $record.catalog = Ensure-Array -Value $Store.catalog
    $record.store = $Store.store
  }

  return $record
}

function Invoke-WithRetry {
  param(
    [scriptblock]$Action,
    [int]$Attempts = 3
  )

  $lastError = $null

  for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
    try {
      return & $Action
    } catch {
      $lastError = $_

      if ($attempt -lt $Attempts) {
        Start-Sleep -Milliseconds (250 * $attempt)
      }
    }
  }

  throw $lastError
}

function Invoke-DemoProvisioning {
  param(
    [hashtable]$Store
  )

  Start-Sleep -Milliseconds 300

  $previewUrl = "{0}{1}/{2}/" -f $script:Config.PublicBaseUrl, $script:Config.LocalStoreBasePath, $Store.siteSlug
  $onboardingUrl = "{0}/onboarding.html?storeId={1}&token={2}" -f $script:Config.PublicBaseUrl, $Store.storeId, $Store.onboardingToken

  return @{
    siteUrl = $previewUrl
    onboardingUrl = $onboardingUrl
    wpSiteId = Get-Random -Minimum 1000 -Maximum 9999
    wpUserId = Get-Random -Minimum 2000 -Maximum 9999
  }
}

function Invoke-WordPressProvisioning {
  param(
    [hashtable]$Store
  )

  if ($script:Config.DemoMode) {
    return Invoke-DemoProvisioning -Store $Store
  }

  if ([string]::IsNullOrWhiteSpace($script:Config.WordPressProvisioningEndpoint)) {
    throw "WordPressProvisioningEndpoint is required when DemoMode is disabled."
  }

  $payload = @{
    storeId = $Store.storeId
    storeName = $Store.storeName
    siteSlug = $Store.siteSlug
    ownerEmail = $Store.ownerEmail
    onboardingToken = $Store.onboardingToken
    status = $Store.status
  }

  return Invoke-WithRetry -Attempts 3 -Action {
    Invoke-RestMethod `
      -Method Post `
      -Uri $script:Config.WordPressProvisioningEndpoint `
      -ContentType "application/json" `
      -Headers @{
        "X-Arturo-Secret" = $script:Config.WordPressSharedSecret
      } `
      -Body ($payload | ConvertTo-Json -Depth 6) `
      -TimeoutSec $script:Config.WordPressTimeoutSeconds
  }
}

function New-DraftStoreRecord {
  param(
    [string]$Email,
    [string]$StoreName,
    [string]$IdempotencyKey
  )

  return Invoke-WithStateLock {
    $state = Read-State

    foreach ($existing in $state.stores) {
      if ($existing.idempotencyKeys -contains $IdempotencyKey) {
        return @{
          created = $false
          store = $existing
        }
      }
    }

    foreach ($existing in $state.stores) {
      if (
        $existing.ownerEmail -eq $Email -and
        $existing.storeName -eq $StoreName -and
        @("creating", "ready_private", "onboarding_in_progress", "published") -contains $existing.status
      ) {
        $existing.idempotencyKeys = Ensure-Array -Value $existing.idempotencyKeys
        $existing.idempotencyKeys += $IdempotencyKey
        Write-State -State $state

        return @{
          created = $false
          store = $existing
        }
      }
    }

    $baseSlug = Normalize-Slug -Value $StoreName
    $slug = $baseSlug
    $suffix = 2

    $existingSlugs = @()

    foreach ($existingSite in (Ensure-Array -Value $state.stores)) {
      if ($null -eq $existingSite) {
        continue
      }

      if ($existingSite -is [hashtable] -and $existingSite.ContainsKey("siteSlug")) {
        $existingSlugs += $existingSite.siteSlug
        continue
      }

      if ($existingSite.PSObject.Properties.Name -contains "siteSlug") {
        $existingSlugs += $existingSite.siteSlug
      }
    }

    while ($existingSlugs -contains $slug) {
      $slug = "{0}-{1}" -f $baseSlug, $suffix
      $suffix++
    }

    $store = @{
      storeId = New-StoreId
      storeName = $StoreName
      siteSlug = $slug
      siteUrl = $null
      onboardingUrl = $null
      ownerEmail = $Email
      status = "creating"
      createdAt = (Get-Date).ToString("o")
      wpSiteId = $null
      wpUserId = $null
      provisioningError = $null
      idempotencyKeys = @($IdempotencyKey)
      onboardingToken = New-OneTimeToken
      onboarding = @{
        currentStep = "confirm-brand"
        completedSteps = @()
        steps = Get-OnboardingSteps
      }
      catalog = Get-SeedCatalog
      store = @{
        published = $false
        isPrivate = $true
      }
    }

    $existingStores = @(Ensure-Array -Value $state.stores)
    $state.stores = @($existingStores + $store)
    Write-State -State $state

    return @{
      created = $true
      store = $store
    }
  }
}

function Update-StoreAfterProvisioning {
  param(
    [string]$StoreId,
    [hashtable]$ProvisioningResult
  )

  Invoke-WithStateLock {
    $state = Read-State
    $store = $state.stores | Where-Object { $_.storeId -eq $StoreId } | Select-Object -First 1

    if (-not $store) {
      throw "Store not found while updating provisioning result."
    }

    $store.siteUrl = $ProvisioningResult.siteUrl
    $store.onboardingUrl = $ProvisioningResult.onboardingUrl
    $store.wpSiteId = $ProvisioningResult.wpSiteId
    $store.wpUserId = $ProvisioningResult.wpUserId
    $store.status = "ready_private"
    $store.provisioningError = $null

    Write-State -State $state
  }
}

function Mark-StoreProvisioningFailed {
  param(
    [string]$StoreId,
    [string]$Message
  )

  Invoke-WithStateLock {
    $state = Read-State
    $store = $state.stores | Where-Object { $_.storeId -eq $StoreId } | Select-Object -First 1

    if ($store) {
      $store.status = "failed"
      $store.provisioningError = $Message
      Write-State -State $state
    }
  }
}

function Update-OnboardingProgress {
  param(
    [string]$StoreId,
    [string]$Token,
    [string]$CurrentStep,
    [string]$CompletedStep
  )

  return Invoke-WithStateLock {
    $state = Read-State
    $store = $state.stores | Where-Object { $_.storeId -eq $StoreId } | Select-Object -First 1

    if (-not $store) {
      throw "Store not found."
    }

    if ($store.onboardingToken -ne $Token) {
      throw "Invalid onboarding token."
    }

    $store.onboarding.completedSteps = Ensure-Array -Value $store.onboarding.completedSteps

    if ($CompletedStep -and -not ($store.onboarding.completedSteps -contains $CompletedStep)) {
      $store.onboarding.completedSteps += $CompletedStep
    }

    if ($CurrentStep) {
      $store.onboarding.currentStep = $CurrentStep
    }

    if ($store.status -eq "ready_private") {
      $store.status = "onboarding_in_progress"
    }

    Write-State -State $state
    return $store
  }
}

function Publish-Store {
  param(
    [string]$StoreId,
    [string]$Token
  )

  return Invoke-WithStateLock {
    $state = Read-State
    $store = $state.stores | Where-Object { $_.storeId -eq $StoreId } | Select-Object -First 1

    if (-not $store) {
      throw "Store not found."
    }

    if ($store.onboardingToken -ne $Token) {
      throw "Invalid onboarding token."
    }

    $store.status = "published"
    $store.store.published = $true
    $store.store.isPrivate = $false

    $store.onboarding.completedSteps = Ensure-Array -Value $store.onboarding.completedSteps

    if (-not ($store.onboarding.completedSteps -contains "publish")) {
      $store.onboarding.completedSteps += "publish"
    }

    $store.onboarding.currentStep = "publish"
    Write-State -State $state
    return $store
  }
}

function Get-RequestJson {
  param(
    [System.Net.HttpListenerRequest]$Request
  )

  $reader = New-Object System.IO.StreamReader($Request.InputStream, $Request.ContentEncoding)
  $content = $reader.ReadToEnd()
  $reader.Dispose()

  if ([string]::IsNullOrWhiteSpace($content)) {
    return @{}
  }

  return $content | ConvertFrom-Json | ConvertTo-NativeObject
}

function Write-JsonResponse {
  param(
    [System.Net.HttpListenerResponse]$Response,
    [int]$StatusCode,
    [object]$Payload
  )

  $json = ConvertTo-JsonText -Payload $Payload
  $bytes = [System.Text.Encoding]::UTF8.GetBytes($json)
  $Response.StatusCode = $StatusCode
  $Response.ContentType = "application/json; charset=utf-8"
  $Response.ContentEncoding = [System.Text.Encoding]::UTF8
  $Response.OutputStream.Write($bytes, 0, $bytes.Length)
  $Response.OutputStream.Close()
}

function Write-FileResponse {
  param(
    [System.Net.HttpListenerResponse]$Response,
    [string]$FilePath
  )

  $extensionMap = @{
    ".html" = "text/html; charset=utf-8"
    ".css" = "text/css; charset=utf-8"
    ".js" = "application/javascript; charset=utf-8"
    ".json" = "application/json; charset=utf-8"
    ".png" = "image/png"
    ".jpg" = "image/jpeg"
    ".jpeg" = "image/jpeg"
    ".svg" = "image/svg+xml"
    ".ico" = "image/x-icon"
  }

  $extension = [System.IO.Path]::GetExtension($FilePath).ToLowerInvariant()
  $contentType = $extensionMap[$extension]

  if (-not $contentType) {
    $contentType = "application/octet-stream"
  }

  $bytes = [System.IO.File]::ReadAllBytes($FilePath)
  $Response.StatusCode = 200
  $Response.ContentType = $contentType
  $Response.OutputStream.Write($bytes, 0, $bytes.Length)
  $Response.OutputStream.Close()
}

function Resolve-StaticFilePath {
  param(
    [string]$RequestPath
  )

  $relativePath = if ($RequestPath -eq "/") { "index.html" } else { $RequestPath.TrimStart("/") }
  $relativePath = $relativePath.Replace("/", [System.IO.Path]::DirectorySeparatorChar)
  $fullPath = [System.IO.Path]::GetFullPath((Join-Path $script:RootPath $relativePath))

  if (-not $fullPath.StartsWith($script:RootPath, [System.StringComparison]::OrdinalIgnoreCase)) {
    return $null
  }

  if (-not (Test-Path $fullPath -PathType Leaf)) {
    return $null
  }

  return $fullPath
}

function Handle-CreateStoreDraft {
  param(
    [System.Net.HttpListenerContext]$Context
  )

  $request = $Context.Request
  $payload = Get-RequestJson -Request $request
  $email = [string](Get-ValueOrDefault -Container $payload -Key "email" -DefaultValue "")
  $storeName = [string](Get-ValueOrDefault -Container $payload -Key "storeName" -DefaultValue "")
  $idempotencyKey = [string](Get-ValueOrDefault -Container $request.Headers -Key "X-Idempotency-Key" -DefaultValue "")

  if ([string]::IsNullOrWhiteSpace($email) -or [string]::IsNullOrWhiteSpace($storeName)) {
    Write-JsonResponse -Response $Context.Response -StatusCode 400 -Payload @{
      error = "Both email and storeName are required."
    }
    return
  }

  if ([string]::IsNullOrWhiteSpace($idempotencyKey)) {
    $idempotencyKey = [guid]::NewGuid().ToString("N")
  }

  $draft = New-DraftStoreRecord -Email $email.Trim() -StoreName $storeName.Trim() -IdempotencyKey $idempotencyKey
  $store = $draft.store

  if ($draft.created -and $store.status -eq "creating") {
    try {
      $provisioningResult = Invoke-WordPressProvisioning -Store $store
      Update-StoreAfterProvisioning -StoreId $store.storeId -ProvisioningResult $provisioningResult
      $store = Get-StoreRecord -StoreId $store.storeId
    } catch {
      Mark-StoreProvisioningFailed -StoreId $store.storeId -Message $_.Exception.Message
      Write-JsonResponse -Response $Context.Response -StatusCode 500 -Payload @{
        error = "Draft store provisioning failed."
        detail = $_.Exception.Message
        storeId = $store.storeId
      }
      return
    }
  }

  Write-JsonResponse -Response $Context.Response -StatusCode 201 -Payload (ConvertTo-PublicStoreRecord -Store $store -IncludeOnboarding:$false)
}

function Handle-GetStoreDraft {
  param(
    [System.Net.HttpListenerContext]$Context,
    [string]$StoreId
  )

  $store = Get-StoreRecord -StoreId $StoreId

  if (-not $store) {
    Write-JsonResponse -Response $Context.Response -StatusCode 404 -Payload @{
      error = "Store draft not found."
    }
    return
  }

  $query = [System.Web.HttpUtility]::ParseQueryString($Context.Request.Url.Query)
  $token = [string](Get-ValueOrDefault -Container $query -Key "token" -DefaultValue "")
  $includeOnboarding = $token -and $store.onboardingToken -eq $token

  Write-JsonResponse -Response $Context.Response -StatusCode 200 -Payload (ConvertTo-PublicStoreRecord -Store $store -IncludeOnboarding:$includeOnboarding)
}

function Handle-GetStorefront {
  param(
    [System.Net.HttpListenerContext]$Context,
    [string]$SiteSlug
  )

  $store = Get-StoreRecordBySlug -SiteSlug $SiteSlug

  if (-not $store) {
    Write-JsonResponse -Response $Context.Response -StatusCode 404 -Payload @{
      error = "Storefront not found."
    }
    return
  }

  Write-JsonResponse -Response $Context.Response -StatusCode 200 -Payload (ConvertTo-PublicStoreRecord -Store $store -IncludeCatalog:$true)
}

function Handle-OnboardingProgress {
  param(
    [System.Net.HttpListenerContext]$Context,
    [string]$StoreId
  )

  try {
    $payload = Get-RequestJson -Request $Context.Request
    $token = [string](Get-ValueOrDefault -Container $payload -Key "token" -DefaultValue "")
    $currentStep = [string](Get-ValueOrDefault -Container $payload -Key "currentStep" -DefaultValue "")
    $completedStep = [string](Get-ValueOrDefault -Container $payload -Key "completedStep" -DefaultValue "")
    $store = Update-OnboardingProgress -StoreId $StoreId -Token $token -CurrentStep $currentStep -CompletedStep $completedStep

    Write-JsonResponse -Response $Context.Response -StatusCode 200 -Payload (ConvertTo-PublicStoreRecord -Store $store -IncludeOnboarding:$true)
  } catch {
    Write-JsonResponse -Response $Context.Response -StatusCode 400 -Payload @{
      error = $_.Exception.Message
    }
  }
}

function Handle-PublishStore {
  param(
    [System.Net.HttpListenerContext]$Context,
    [string]$StoreId
  )

  try {
    $payload = Get-RequestJson -Request $Context.Request
    $token = [string](Get-ValueOrDefault -Container $payload -Key "token" -DefaultValue "")
    $store = Publish-Store -StoreId $StoreId -Token $token

    Write-JsonResponse -Response $Context.Response -StatusCode 200 -Payload (ConvertTo-PublicStoreRecord -Store $store -IncludeOnboarding:$true)
  } catch {
    Write-JsonResponse -Response $Context.Response -StatusCode 400 -Payload @{
      error = $_.Exception.Message
    }
  }
}

function Process-Request {
  param(
    [System.Net.HttpListenerContext]$Context
  )

  $request = $Context.Request
  $path = $request.Url.AbsolutePath
  $method = $request.HttpMethod.ToUpperInvariant()

  try {
    if ($method -eq "POST" -and $path -eq "/api/store-drafts") {
      Handle-CreateStoreDraft -Context $Context
      return
    }

    if ($path -match "^/api/storefronts/([^/]+)$" -and $method -eq "GET") {
      Handle-GetStorefront -Context $Context -SiteSlug $Matches[1]
      return
    }

    if ($path -match "^/api/store-drafts/([^/]+)/onboarding-progress$" -and $method -eq "POST") {
      Handle-OnboardingProgress -Context $Context -StoreId $Matches[1]
      return
    }

    if ($path -match "^/api/store-drafts/([^/]+)/publish$" -and $method -eq "POST") {
      Handle-PublishStore -Context $Context -StoreId $Matches[1]
      return
    }

    if ($path -match "^/api/store-drafts/([^/]+)$" -and $method -eq "GET") {
      Handle-GetStoreDraft -Context $Context -StoreId $Matches[1]
      return
    }

    if ($path -match "^/stores/([^/]+)/?$" -and $method -eq "GET") {
      $storefrontFile = Join-Path $script:RootPath "storefront.html"

      if (-not (Test-Path $storefrontFile -PathType Leaf)) {
        Write-JsonResponse -Response $Context.Response -StatusCode 404 -Payload @{
          error = "Storefront template missing."
        }
        return
      }

      Write-FileResponse -Response $Context.Response -FilePath $storefrontFile
      return
    }

    if ($method -ne "GET") {
      Write-JsonResponse -Response $Context.Response -StatusCode 405 -Payload @{
        error = "Method not allowed."
      }
      return
    }

    $filePath = Resolve-StaticFilePath -RequestPath $path

    if (-not $filePath) {
      Write-JsonResponse -Response $Context.Response -StatusCode 404 -Payload @{
        error = "Not found."
      }
      return
    }

    Write-FileResponse -Response $Context.Response -FilePath $filePath
  } catch {
    Write-JsonResponse -Response $Context.Response -StatusCode 500 -Payload @{
      error = "Unhandled server error."
      detail = $_.Exception.Message
      script = $_.InvocationInfo.PositionMessage
    }
  }
}

Ensure-DataStore

if ($ValidateOnly) {
  Write-Host "Configuration valid."
  Write-Host ("DemoMode: {0}" -f $script:Config.DemoMode)
  Write-Host ("PublicBaseUrl: {0}" -f $script:Config.PublicBaseUrl)
  Write-Host ("DataFile: {0}" -f $script:Config.DataFile)
  exit 0
}

$listener = [System.Net.HttpListener]::new()
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
$listener.Start()

Write-Host ("Arturo Co server listening at http://127.0.0.1:{0}" -f $Port)
Write-Host ("DemoMode: {0}" -f $script:Config.DemoMode)

try {
  while ($listener.IsListening) {
    try {
      $context = $listener.GetContext()
      Process-Request -Context $context
    } catch [System.Net.HttpListenerException] {
      break
    }
  }
} finally {
  if ($listener.IsListening) {
    $listener.Stop()
  }

  $listener.Close()
}
