param(
    [string]$ExpectedVersion = "0.3.0",
    [ValidateSet("Fast", "Integration", "Full")]
    [string]$Tier = "Full",
    [string[]]$TestName = @(),
    [switch]$NoReceipt
)

$receiptModeAtStart = if ($NoReceipt.IsPresent) {
    "disabled"
} elseif ($Tier -ne "Full") {
    "non-full"
} elseif ($TestName.Count -gt 0) {
    "selected"
} else {
    "full"
}

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$engineeringIndex = Get-Content -LiteralPath (Join-Path $repoRoot "docs/engineering-index.md") -Raw
Import-Module (Join-Path $PSScriptRoot "PowerShellCompatibility.psm1") -Force
$failed = $false
$testCount = 0
$skippedCount = 0
$runStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$integrationTests = @(
    "validate-pack ignores local config overrides",
    "validate-pack fails when private endpoint is committed",
    "validate-pack fails when required safety doc is missing",
    "release packaging scripts define archives, checksums, and sanitized dry runs",
    "standalone local LLM IDE package is narrow and safe",
    "project classifier selects sanitized rule packs across generated ecosystems",
    "sample repository factory creates expected fixtures",
    "medium language workflow matrix is complete and evidence-gated",
    "runtime context generation captures useful files and excludes build output",
    "runtime context generation fails for missing target repository",
    "runtime context generation accepts shell-friendly argument aliases",
    "install script dry run does not modify target repository",
    "install script activates only evidence-backed project rule packs",
    "install script auto model config dry run is explicit",
    "install script read-only profile omits edit roles",
    "install script approved-write profile maps to model lanes",
    "install script model lanes generate scoped roles",
    "validated model installer updates local-only config",
    "validated model installer dry run is local only",
    "install script global config dry run is explicit",
    "install script backs up existing .continue and excludes local config",
    "install script writes global config with target references and omits rules by default",
    "install script can include rules in global config by explicit opt-in",
    "install script supports centralized shared assets and global config",
    "install script refuses to target pack repository",
    "install script accepts shell-friendly argument aliases",
    "runtime validation fails before CLI execution for missing target repository",
    "runtime output verifier catches invented filenames and unsupported claims",
    "runtime validation runner writes verification outputs",
    "online model discovery parses a local fixture without network",
    "online model discovery supports local VRAM annotation without leaking profiles",
    "online model discovery normalizes Ollama and Hugging Face fixtures",
    "model catalog assembly is license hardware evidence and input safe",
    "hardware-aware recommendation scripts emit sanitized model lanes",
    "capability evidence v2 blocks cross-surface inheritance and aggregates conservatively",
    "lane-specific scoring keeps write conservative and prefers fitting capacity for plan and review",
    "recommended agent config generation writes local-only config",
    "workflow registry defines stable UI entry points",
    "workflow chooser summarizes registry commands",
    "onboarding generators share common engines",
    "agent surface adapters plan installs configure and report health safely",
    "capability registry and deterministic routing enforce policy boundaries",
    "general AI sessions are repository optional and dry-run first",
    "local text capabilities are session bound and typed",
    "conversation history foundation is typed bounded and effect free",
    "local web MVP is loopback-only and unloads models",
    "system readiness and setup planning remain effect free",
    "local web setup wizard completes in a headless browser",
    "provider discovery and engineering routing preserve policy boundaries",
    "optional LLM routing is advisory and registry gated",
    "local image capability is session bound typed and evidence gated",
    "release readiness gate checks core release invariants",
    "model scorecard summarizes capability evidence without cross-surface inheritance",
    "evidence dashboard summarizes catalog and surface status",
    "beginner setup plan maps first-run commands to workflows",
    "Haven 42 menu groups workflows by user intent",
    "local agent health check reports setup status",
    "local agent cleanup workflow is dry-run first",
    "wiki synchronization is deterministic and hosted"
)

function Add-TestPass {
    param(
        [string]$Name,
        [long]$ElapsedMilliseconds
    )

    Write-Host "PASS $Name [$ElapsedMilliseconds ms]" -ForegroundColor Green
}

function Add-TestFailure {
    param(
        [string]$Name,
        [string]$Message
    )

    Write-Host "FAIL $Name - $Message" -ForegroundColor Red
    $script:failed = $true
}

function Invoke-PackTest {
    param(
        [string]$Name,
        [scriptblock]$Test
    )

    $isIntegration = $script:integrationTests -contains $Name
    if ($script:TestName.Count -gt 0 -and $script:TestName -notcontains $Name) {
        $script:skippedCount++
        return
    }
    if (($script:Tier -eq "Fast" -and $isIntegration) -or ($script:Tier -eq "Integration" -and -not $isIntegration)) {
        $script:skippedCount++
        return
    }

    $script:testCount++
    $stopwatch = [System.Diagnostics.Stopwatch]::StartNew()

    try {
        & $Test
        $stopwatch.Stop()
        Add-TestPass -Name $Name -ElapsedMilliseconds $stopwatch.ElapsedMilliseconds
    }
    catch {
        $stopwatch.Stop()
        $failureMessage = $_.Exception.Message
        if ($_.InvocationInfo -and $_.InvocationInfo.ScriptLineNumber) {
            $failureMessage += " (test-pack.ps1 line $($_.InvocationInfo.ScriptLineNumber))"
        }
        Add-TestFailure -Name $Name -Message $failureMessage
    }
}

function Get-GitReceiptValue {
    param(
        [string[]]$Arguments,
        [string]$Operation
    )

    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $output = @(& git -C $script:repoRoot @Arguments 2>$null)
        $gitExitCode = $LASTEXITCODE
        $value = $output | Select-Object -First 1
        if ($gitExitCode -eq 0 -and $value) {
            return $value.Trim()
        }
        if ($attempt -lt 3) { Start-Sleep -Milliseconds 150 }
    }
    throw "receipt-git-failed:$Operation"
}

function Write-TestReceipt {
    if ($script:receiptModeAtStart -in @("disabled", "non-full")) { return }
    if ($script:receiptModeAtStart -eq "selected") {
        Write-Host "Receipt not written: selected tests cannot produce a Full-test receipt." -ForegroundColor Yellow
        return
    }

    $unstaged = Invoke-NativeCapture -FilePath "git" -Arguments @("-C", $repoRoot, "diff", "--quiet", "--")
    $untracked = Invoke-NativeCapture -FilePath "git" -Arguments @("-C", $repoRoot, "ls-files", "--others", "--exclude-standard")
    if (
        $unstaged.ExitCode -ne 0 -or
        $untracked.ExitCode -ne 0 -or
        -not [string]::IsNullOrWhiteSpace($untracked.Output)
    ) {
        Write-Host "Receipt not written: stage every intended file and remove unstaged or untracked changes." -ForegroundColor Yellow
        return
    }

    $commit = Get-GitReceiptValue -Arguments @("rev-parse", "HEAD") -Operation "rev-parse-head"
    $tree = Get-GitReceiptValue -Arguments @("write-tree") -Operation "write-tree"
    $headTree = Get-GitReceiptValue -Arguments @("rev-parse", "HEAD^{tree}") -Operation "rev-parse-head-tree"
    $gitDirectory = Get-GitReceiptValue -Arguments @("rev-parse", "--git-dir") -Operation "rev-parse-git-dir"
    if (-not [System.IO.Path]::IsPathRooted($gitDirectory)) {
        $gitDirectory = Join-Path $repoRoot $gitDirectory
    }
    $source = if ($tree -eq $headTree) { "head" } else { "index" }

    @(
        "schema=3",
        "commit=$commit",
        "tree=$tree",
        "source=$source",
        "tier=full",
        "runner=windows"
    ) | Set-Content -LiteralPath (Join-Path $gitDirectory "haven-42-test-receipt-v1") -Encoding UTF8
    Write-Host "Wrote exact-tree full-test receipt for $commit."
}

function Assert-True {
    param(
        [bool]$Condition,
        [string]$Message
    )

    if (-not $Condition) {
        throw $Message
    }
}

function Assert-Equal {
    param(
        $Actual,
        $Expected,
        [string]$Message
    )

    if ($Actual -ne $Expected) {
        throw "$Message Expected '$Expected' but got '$Actual'."
    }
}

function Invoke-CommandCapture {
    param(
        [string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$WorkingDirectory = $repoRoot
    )

    function ConvertTo-WindowsProcessArgument {
        param([AllowEmptyString()][string]$Value)

        if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
        $builder = New-Object System.Text.StringBuilder
        [void]$builder.Append('"')
        $slashes = 0
        foreach ($character in $Value.ToCharArray()) {
            if ($character -eq '\') {
                $slashes++
                continue
            }
            if ($character -eq '"') {
                [void]$builder.Append(('\' * (($slashes * 2) + 1)))
                [void]$builder.Append('"')
                $slashes = 0
                continue
            }
            if ($slashes -gt 0) {
                [void]$builder.Append(('\' * $slashes))
                $slashes = 0
            }
            [void]$builder.Append($character)
        }
        if ($slashes -gt 0) { [void]$builder.Append(('\' * ($slashes * 2))) }
        [void]$builder.Append('"')
        return $builder.ToString()
    }

    $powerShell = Get-Command pwsh -ErrorAction Stop | Select-Object -First 1
    $processArguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $FilePath) + @($Arguments)
    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $powerShell.Source
    $startInfo.Arguments = (@($processArguments | ForEach-Object { ConvertTo-WindowsProcessArgument ([string]$_) }) -join ' ')
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    [void]$process.Start()
    $stdout = $process.StandardOutput.ReadToEndAsync()
    $stderr = $process.StandardError.ReadToEndAsync()
    $process.WaitForExit()
    $exitCode = $process.ExitCode
    $output = @($stdout.Result, $stderr.Result) | Where-Object { -not [string]::IsNullOrEmpty($_) }
    $process.Dispose()

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output = ($output -join "`n")
    }
}

function Get-TestBashPath {
    $gitBash = Join-Path $env:ProgramFiles "Git\bin\bash.exe"
    if (Test-Path -LiteralPath $gitBash) { return $gitBash }

    $bash = Get-Command bash -ErrorAction SilentlyContinue
    if ($bash -and $bash.Source -notmatch '\\WindowsApps\\bash\.exe$') {
        return $bash.Source
    }

    return $null
}

function Copy-RepositoryForTest {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "continue-pack-test-$([guid]::NewGuid())"
    New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

    try {
        $rawPaths = (& git -C $repoRoot ls-files --cached --others --exclude-standard -z) -join "`n"
        if ($LASTEXITCODE -ne 0) {
            throw "Could not enumerate the Git-bounded repository fixture."
        }
        $rawDeletedPaths = (& git -C $repoRoot ls-files --deleted -z) -join "`n"
        if ($LASTEXITCODE -ne 0) {
            throw "Could not enumerate pending repository deletions."
        }

        $relativePaths = @($rawPaths -split "`0" | Where-Object { $_ })
        if ($relativePaths.Count -eq 0) {
            throw "The Git-bounded repository fixture is empty."
        }

        $stringComparer = if ($IsWindows) {
            [System.StringComparer]::OrdinalIgnoreCase
        } else {
            [System.StringComparer]::Ordinal
        }
        $comparison = if ($IsWindows) {
            [System.StringComparison]::OrdinalIgnoreCase
        } else {
            [System.StringComparison]::Ordinal
        }
        $deletedPaths = [System.Collections.Generic.HashSet[string]]::new($stringComparer)
        foreach ($deletedPath in @($rawDeletedPaths -split "`0" | Where-Object { $_ })) {
            [void]$deletedPaths.Add($deletedPath)
        }
        $sourceRoot = [System.IO.Path]::GetFullPath($repoRoot).TrimEnd(
            [System.IO.Path]::DirectorySeparatorChar,
            [System.IO.Path]::AltDirectorySeparatorChar
        )
        $destinationRoot = [System.IO.Path]::GetFullPath($tempRoot).TrimEnd(
            [System.IO.Path]::DirectorySeparatorChar,
            [System.IO.Path]::AltDirectorySeparatorChar
        )
        $sourcePrefix = $sourceRoot + [System.IO.Path]::DirectorySeparatorChar
        $destinationPrefix = $destinationRoot + [System.IO.Path]::DirectorySeparatorChar
        $checkedSourceDirectories = [System.Collections.Generic.HashSet[string]]::new($stringComparer)

        foreach ($relativePath in $relativePaths) {
            if ([System.IO.Path]::IsPathRooted($relativePath)) {
                throw "Git returned an unsafe rooted fixture path."
            }

            $platformPath = $relativePath.Replace(
                [System.IO.Path]::AltDirectorySeparatorChar,
                [System.IO.Path]::DirectorySeparatorChar
            )
            $source = [System.IO.Path]::GetFullPath((Join-Path $sourceRoot $platformPath))
            $destination = [System.IO.Path]::GetFullPath((Join-Path $destinationRoot $platformPath))
            if (-not $source.StartsWith($sourcePrefix, $comparison) -or
                -not $destination.StartsWith($destinationPrefix, $comparison)) {
                throw "Git returned a fixture path outside an approved root."
            }

            if (-not (Test-Path -LiteralPath $source -PathType Leaf)) {
                if ($deletedPaths.Contains($relativePath)) {
                    # Preserve pending tracked deletions in the disposable fixture.
                    continue
                }
                throw "A Git-enumerated repository fixture file is missing: $relativePath"
            }
            $sourceItem = Get-Item -LiteralPath $source -Force
            $sourceLinkTarget = [string]($sourceItem.Target -join "")
            if ($sourceItem.LinkType -in @("SymbolicLink", "Junction") -or
                -not [string]::IsNullOrEmpty($sourceLinkTarget)) {
                throw "Repository fixture files must not use symbolic links or junctions: $relativePath"
            }

            $sourceParent = Split-Path -Parent $source
            while (-not $sourceParent.Equals($sourceRoot, $comparison)) {
                if (-not $sourceParent.StartsWith($sourcePrefix, $comparison)) {
                    throw "A repository fixture parent escaped the approved source root."
                }
                if ($checkedSourceDirectories.Add($sourceParent)) {
                    $parentItem = Get-Item -LiteralPath $sourceParent -Force
                    $parentLinkTarget = [string]($parentItem.Target -join "")
                    if ($parentItem.LinkType -in @("SymbolicLink", "Junction") -or
                        -not [string]::IsNullOrEmpty($parentLinkTarget)) {
                        throw "Repository fixture directories must not use symbolic links or junctions."
                    }
                }
                $sourceParent = Split-Path -Parent $sourceParent
            }

            $destinationParent = Split-Path -Parent $destination
            New-Item -ItemType Directory -Force -Path $destinationParent | Out-Null
            Copy-Item -LiteralPath $source -Destination $destination -Force
        }

        & git -c init.templateDir= init --quiet $tempRoot
        if ($LASTEXITCODE -ne 0) {
            throw "Could not initialize the isolated Git-bounded repository fixture."
        }
        return $tempRoot
    }
    catch {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        throw
    }
}

function Invoke-TempValidation {
    param(
        [string]$TempRoot,
        [string[]]$Arguments = @()
    )

    $scriptPath = Join-Path $TempRoot "scripts/validate-pack.ps1"
    return Invoke-CommandCapture -FilePath $scriptPath -Arguments $Arguments -WorkingDirectory $TempRoot
}

Invoke-PackTest "validate-pack succeeds for repository" {
    $result = Invoke-CommandCapture -FilePath (Join-Path $repoRoot "scripts/validate-pack.ps1")
    Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "validate-pack should succeed."
    Assert-True -Condition ($result.Output -match "Validation passed\.") -Message "Validation pass message was not found."
}

function Invoke-NativeCapture {
    param(
        [string]$FilePath,
        [string[]]$Arguments = @()
    )

    $previousErrorActionPreference = $ErrorActionPreference
    try {
        # Windows PowerShell 5.1 represents redirected native stderr as error
        # records. Capture it without letting ordinary test-runner output abort
        # the harness; the native exit code remains authoritative.
        $ErrorActionPreference = "Continue"
        $output = @(& $FilePath @Arguments 2>&1)
        $exitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $previousErrorActionPreference
    }

    return [pscustomobject]@{
        ExitCode = $exitCode
        Output = ($output -join "`n")
    }
}

Invoke-PackTest "validate-pack privacy scan is Git bounded" {
    $windowsValidator = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/validate-pack.ps1") -Raw
    $sharedValidator = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/validate-pack.shared.sh") -Raw
    Assert-True -Condition ($windowsValidator -match "ls-files --cached --others --exclude-standard -z") -Message "PowerShell validation should scan only Git-bounded tracked and non-ignored files."
    Assert-True -Condition ($windowsValidator -notmatch 'Get-ChildItem -LiteralPath \$repoRoot -Recurse') -Message "PowerShell validation must not recurse through ignored artifact directories."
    Assert-True -Condition ($sharedValidator -match "ls-files --cached --others --exclude-standard -z") -Message "Shared validation should scan only Git-bounded tracked and non-ignored files."
    Assert-True -Condition ($sharedValidator -notmatch 'find "\$REPO_ROOT" -type f') -Message "Shared validation must not recurse through ignored artifact directories."
}

Invoke-PackTest "validate-pack fails for wrong expected version" {
    $result = Invoke-CommandCapture -FilePath (Join-Path $repoRoot "scripts/validate-pack.ps1") -Arguments @("-ExpectedVersion", "0.0.0")
    Assert-True -Condition ($result.ExitCode -ne 0) -Message "validate-pack should fail for a mismatched version."
    Assert-True -Condition ($result.Output -match "FAIL config version is 0\.0\.0") -Message "Expected version failure was not reported."
}

Invoke-PackTest "validate-pack ignores local config overrides" {
    $tempRoot = Copy-RepositoryForTest

    try {
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRoot "dist"))) -Message "Disposable validation fixtures must exclude ignored build output."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRoot ".privacy-rewrite-backup"))) -Message "Disposable validation fixtures must exclude ignored privacy backups."
        $privateEndpoint = "http://" + "192" + ".168.0.10:11434"
        $localConfigPath = Join-Path $tempRoot ".continue/config.local.test.yaml"
        "models:`n  - apiBase: $privateEndpoint" | Set-Content -LiteralPath $localConfigPath

        $result = Invoke-TempValidation -TempRoot $tempRoot
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Local config override should be ignored by private endpoint scanning."
        Assert-True -Condition ($result.Output -match "Validation passed\.") -Message "Validation pass message was not found."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "validate-pack fails when private endpoint is committed" {
    $tempRoot = Copy-RepositoryForTest

    try {
        $privateEndpoint = "http://" + "192" + ".168.0.10:11434"
        "Do not commit $privateEndpoint" | Set-Content -LiteralPath (Join-Path $tempRoot "docs/private-endpoint-test.md")

        $result = Invoke-TempValidation -TempRoot $tempRoot
        Assert-True -Condition ($result.ExitCode -ne 0) -Message "Validation should fail for committed private endpoint text."
        Assert-True -Condition ($result.Output -match "FAIL no private IP address committed") -Message "Private endpoint failure was not reported."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "validate-pack fails when required safety doc is missing" {
    $tempRoot = Copy-RepositoryForTest

    try {
        Remove-Item -LiteralPath (Join-Path $tempRoot "docs/local-config-safety.md") -Force

        $result = Invoke-TempValidation -TempRoot $tempRoot
        Assert-True -Condition ($result.ExitCode -ne 0) -Message "Validation should fail when a required doc is missing."
        Assert-True -Condition ($result.Output -match "FAIL required file exists: docs/local-config-safety.md") -Message "Missing safety doc failure was not reported."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "GitHub Actions dependencies are current and monitored" {
    $workflowPath = Join-Path $repoRoot ".github/workflows/validate-pack.yml"
    $dependabotPath = Join-Path $repoRoot ".github/dependabot.yml"
    $generatorPaths = @(
        (Join-Path $repoRoot "scripts/generate-sample-repositories.ps1"),
        (Join-Path $repoRoot "scripts/generate-sample-repositories.shared.sh")
    )
    $actionSources = (Get-Content -LiteralPath $workflowPath -Raw) + "`n" + (($generatorPaths | ForEach-Object { Get-Content -LiteralPath $_ -Raw }) -join "`n")
    $dependabot = Get-Content -LiteralPath $dependabotPath -Raw

    $checkoutSha = "3d3c42e5aac5ba805825da76410c181273ba90b1"
    $setupPythonSha = "6d4fd22b20465ccc0f7354476588e8df7c9ca0e0"
    Assert-True -Condition ($actionSources -notmatch "actions/checkout@(v\d+|main|master)\b") -Message "Checkout references must not use mutable tags or branches."
    Assert-Equal -Actual ([regex]::Matches($actionSources, "actions/checkout@$checkoutSha\b").Count) -Expected 9 -Message "All live and generated workflows should pin the reviewed checkout v7.0.1 commit."
    Assert-Equal -Actual ([regex]::Matches($actionSources, "persist-credentials:\s*false").Count) -Expected 9 -Message "Every checkout should disable persisted credentials."
    Assert-Equal -Actual ([regex]::Matches($actionSources, "actions/setup-python@$setupPythonSha\b").Count) -Expected 1 -Message "The package matrix should pin setup-python v7.1.0 exactly once."
    Assert-True -Condition ($actionSources -match 'python-version:\s*"3\.14\.6"') -Message "Portable packages should use one exact Python patch version on every native runner."
    foreach ($runner in @("windows-2025", "ubuntu-24.04", "macos-15")) {
        Assert-True -Condition ($actionSources -match [regex]::Escape("- os: $runner")) -Message "Portable runner labels should be versioned: $runner"
    }
    $workflow = Get-Content -LiteralPath $workflowPath -Raw
    Assert-True -Condition ($workflow -match "(?m)^concurrency:" -and $workflow -match "timeout-minutes:") -Message "Validation workflow should bound concurrency and job duration."
    Assert-True -Condition ($dependabot -match "package-ecosystem:\s*github-actions") -Message "Dependabot should monitor GitHub Actions dependencies."
    Assert-True -Condition ($dependabot -match "interval:\s*weekly") -Message "GitHub Actions dependency checks should run weekly."
    Assert-True -Condition ($dependabot -match '(?s)package-ecosystem:\s*pip\s+directory:\s*/\.github\s+schedule:\s+interval:\s*weekly') -Message "Dependabot should monitor isolated security tooling weekly."
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 should be available for repository policy verification."
    $policyOutput = @(& $python.Source (Join-Path $repoRoot "scripts/verify-github-repository-policy.py") --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Committed workflow and GitHub repository policy should remain aligned: $($policyOutput -join [Environment]::NewLine)"
    Assert-True -Condition (($policyOutput -join "`n") -match "with 34 hostile checks") -Message "Workflow policy must reject excessive permissions, unbounded execution, persisted credentials, unsafe artifacts, report drift, and release publication."
    $reportOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-github-alpha-usage-report.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Aggregate Alpha usage reporting should pass offline hostile tests: $($reportOutput -join [Environment]::NewLine)"
    Assert-True -Condition (($reportOutput -join "`n") -match "26 checks") -Message "Alpha reporting must reject hostile identities, counts, traffic, API responses, redirects, timestamps, and escaped output paths without collecting individuals."
}

Invoke-PackTest "Windows PowerShell 5.1 and PowerShell 7 compatibility is enforced" {
    $compatibilityPath = Join-Path $repoRoot "scripts/test-powershell-compatibility.ps1"
    $compatibility = Get-Content -LiteralPath $compatibilityPath -Raw
    $workflow = Get-Content -LiteralPath (Join-Path $repoRoot ".github/workflows/validate-pack.yml") -Raw
    $documentation = Get-Content -LiteralPath (Join-Path $repoRoot "docs/compatibility.md") -Raw

    Assert-True -Condition ($compatibility -match '\[version\]"5\.1"') -Message "Compatibility validation should preserve Windows PowerShell 5.1 as the minimum."
    Assert-True -Condition ($compatibility -match 'misidentified the host platform') -Message "Compatibility validation should reject PowerShell 5.1 Windows platform misidentification."
    Assert-True -Condition ($compatibility -match 'reported an unknown operating system') -Message "Compatibility validation should reject an unknown Windows operating system."
    Assert-True -Condition ($compatibility -match 'Language\.Parser\]::ParseFile') -Message "Compatibility validation should parse every PowerShell source file with the active engine."
    Assert-True -Condition ($compatibility -match 'get-local-model-profile\.windows\.ps1' -and $compatibility -match 'ConvertFrom-Json') -Message "Compatibility validation should run a read-only Windows profile smoke under each engine."
    Assert-True -Condition ($workflow -match 'Validate Windows PowerShell 5\.1 compatibility\s*\r?\n\s*shell: powershell') -Message "Hosted Windows validation should run the compatibility gate in Windows PowerShell 5.1."
    Assert-True -Condition ($workflow -match 'Validate PowerShell 7 compatibility\s*\r?\n\s*shell: pwsh') -Message "Hosted Windows validation should run the compatibility gate in PowerShell 7."
    Assert-True -Condition ($documentation -match 'Windows PowerShell 5\.1' -and $documentation -match 'PowerShell 7') -Message "Compatibility documentation should state both supported Windows engines."
}

Invoke-PackTest "test tiers are timed and exact-tree receipt gated" {
    $windowsRunner = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/test-pack.ps1") -Raw
    $sharedRunner = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/test-pack.shared.sh") -Raw
    $pushHook = Get-Content -LiteralPath (Join-Path $repoRoot ".githooks/pre-push") -Raw
    $commitHook = Get-Content -LiteralPath (Join-Path $repoRoot ".githooks/pre-commit") -Raw
    $workflow = Get-Content -LiteralPath (Join-Path $repoRoot ".github/workflows/validate-pack.yml") -Raw
    $doc = Get-Content -LiteralPath (Join-Path $repoRoot "docs/test-tiers.md") -Raw
    Assert-True -Condition ($windowsRunner -match 'ValidateSet\("Fast", "Integration", "Full"\)' -and $windowsRunner -match "Stopwatch") -Message "Windows tests should expose timed Fast, Integration, and Full tiers."
    Assert-True -Condition ($windowsRunner -match "ls-files --cached --others --exclude-standard -z" -and $windowsRunner -match 'LinkType -in @\("SymbolicLink", "Junction"\)' -and $windowsRunner -match 'IsNullOrEmpty\(\$sourceLinkTarget\)') -Message "Windows disposable repository fixtures should include current non-ignored Git content, reject actual linked files, and allow empty OneDrive link metadata."
    Assert-True -Condition ($sharedRunner -match 'fast\|integration\|full' -and $sharedRunner -match "RUN_STARTED_SECONDS") -Message "Native tests should expose timed Fast, Integration, and Full tiers."
    Assert-True -Condition ($windowsRunner -match "haven-42-test-receipt-v1" -and $sharedRunner -match "haven-42-test-receipt-v1") -Message "Both runners should write the same receipt contract."
    Assert-True -Condition ($windowsRunner -match '\$receiptModeAtStart = if \(\$NoReceipt\.IsPresent\)' -and $windowsRunner -match '\$script:receiptModeAtStart -eq "selected"' -and $windowsRunner -match '\$gitExitCode = \$LASTEXITCODE' -and $windowsRunner -match "selected tests cannot produce a Full-test receipt" -and $windowsRunner -match "receipt-git-failed:write-tree") -Message "Windows Full receipts must capture their invocation mode, reject selected-test runs, capture native exit status before pipelines, and fail closed on Git metadata errors."
    Assert-True -Condition ($pushHook -match "Exact content-tree full-test receipt found" -and $pushHook -match "HEAD\^\{tree\}" -and $pushHook -match "schema=3" -and $pushHook -match "ensure-test-python3\.shared\.sh" -and $pushHook -match "ensure_test_python3") -Message "Pre-push should use validated Python 3 and require a schema-v3 exact content-tree receipt."
    $localEnvironmentClear = $pushHook.IndexOf("git rev-parse --local-env-vars", [System.StringComparison]::Ordinal)
    $privacyValidation = $pushHook.IndexOf("verify-public-repository-privacy.py", [System.StringComparison]::Ordinal)
    Assert-True -Condition ($localEnvironmentClear -ge 0 -and $privacyValidation -gt $localEnvironmentClear) -Message "Pre-push should clear inherited repository-local Git variables before tests create disposable repositories."
    Assert-True -Condition ($commitHook -match "ensure-test-python3\.shared\.sh" -and $commitHook -match "security-review-gate\.py" -and $commitHook -match "verify-pre-commit-readiness\.py" -and $commitHook -match "sync-wiki\.ps1" -and $commitHook -match "sync-wiki\.shared\.sh") -Message "Pre-commit should use validated Python 3, require exact staged-tree security and Full receipts, and check an available wiki clone with the native platform runner."
    Assert-True -Condition ($workflow -match "-Tier Full -NoReceipt" -and $workflow -match "--tier full --no-receipt") -Message "Hosted CI should always run Full without trusting local receipts."
    Assert-True -Condition (([regex]::Matches($workflow, "Run pack validation")).Count -eq 0) -Message "Hosted CI should not run validation separately when Full tests already include it."
    Assert-True -Condition ($doc -match "GitHub Actions always runs Full independently") -Message "Test-tier docs should preserve hosted CI authority."
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for pre-commit hostile tests."
    $preCommitOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pre-commit-readiness.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Pre-commit readiness hostile tests should pass."
    Assert-True -Condition (($preCommitOutput -join "`n") -match "Pre-commit readiness hostile tests passed") -Message "Pre-commit readiness must reject missing or stale receipts, partial staging, and untracked files."
    $securityReviewOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-security-review-gate.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Security-review gate hostile tests should pass."
    Assert-True -Condition (($securityReviewOutput -join "`n") -match "Security review gate hostile tests passed: 13 checks") -Message "Security-review gate must reject missing, stale, findings-bearing, incomplete, case-varied, and binary review states."
    $preMergeOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pre-merge-readiness.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Pre-merge readiness hostile tests should pass."
    Assert-True -Condition (($preMergeOutput -join "`n") -match "Pre-merge readiness hostile tests passed: 12 checks") -Message "Pre-merge readiness must reject repository confusion, unsafe history, hostile ignored inputs, and command injection."
    $preMergeSource = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/check-pre-merge-readiness.py") -Raw
    $preMergeConfig = Get-Content -LiteralPath (Join-Path $repoRoot "config/pre-merge-readiness.json") -Raw | ConvertFrom-Json
    Assert-True -Condition ($preMergeSource -match "wrong-origin-repository" -and $preMergeSource -match "detached-head" -and $preMergeSource -match 'relation in \{"behind", "diverged"\}') -Message "Pre-merge readiness should fail closed on repository and history confusion."
    Assert-True -Condition ($preMergeConfig.testGroups[-1].id -eq "repository-core" -and $preMergeConfig.fullGate.windows -match "Tier Full") -Message "Changed files should always map to a fallback spot gate while preserving Full before push."
}

Invoke-PackTest "commands and workflows resolve for the active operating system" {
    $modulePath = Join-Path $repoRoot "scripts/CommandResolution.psm1"
    Import-Module $modulePath -Force
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "command-resolution-test-$([guid]::NewGuid())"
    New-Item -ItemType Directory -Path $tempRoot | Out-Null

    try {
        $scriptShim = Join-Path $tempRoot "mock-agent.ps1"
        $cmdShim = Join-Path $tempRoot "mock-agent.cmd"
        $standaloneScript = Join-Path $tempRoot "standalone.ps1"
        "param()`nexit 0" | Set-Content -LiteralPath $scriptShim
        "@exit /b 0" | Set-Content -LiteralPath $cmdShim
        "param()`nexit 0" | Set-Content -LiteralPath $standaloneScript

        $shimResolution = Resolve-ExternalCommand -Command $scriptShim
        $runningOnWindows = if (Get-Variable -Name IsWindows -ErrorAction SilentlyContinue) { [bool]$IsWindows } else { $env:OS -eq 'Windows_NT' }
        if ($runningOnWindows) {
            Assert-Equal -Actual $shimResolution.LaunchKind -Expected "windows-cmd-shim" -Message "Windows should prefer the adjacent cmd shim."
            Assert-Equal -Actual $shimResolution.FilePath -Expected $cmdShim -Message "Windows cmd shim path should be preserved."
        }
        else {
            Assert-Equal -Actual $shimResolution.LaunchKind -Expected "powershell-script" -Message "Unix PowerShell should launch ps1 scripts through pwsh."
        }

        $scriptResolution = Resolve-ExternalCommand -Command $standaloneScript
        Assert-Equal -Actual $scriptResolution.LaunchKind -Expected "powershell-script" -Message "Standalone ps1 scripts should use an explicit PowerShell host."
        Assert-True -Condition ($scriptResolution.ArgumentPrefix -match "-NoProfile -File") -Message "PowerShell script resolution should include an explicit file invocation."

        $pythonResolution = Resolve-Python3Command
        Assert-True -Condition ($pythonResolution.CommandType -eq "Application") -Message "Python 3 should resolve to an executable application."
        Assert-True -Condition ($pythonResolution.Source -notmatch '(?i)\\Microsoft\\WindowsApps\\python3?\.exe$') -Message "Python resolution must reject inaccessible Windows Store aliases."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }

    $registry = Get-Content -LiteralPath (Join-Path $repoRoot "config/workflows.json") -Raw | ConvertFrom-Json
    foreach ($workflow in $registry.workflows) {
        foreach ($platform in @("windows", "linux", "macos")) {
            $entryPoint = [string]$workflow.entryPoints.$platform
            Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($entryPoint)) -Message "$($workflow.id) should define a $platform entry point."
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $entryPoint)) -Message "$($workflow.id) $platform entry point should exist: $entryPoint"
        }
        Assert-True -Condition ([string]$workflow.entryPoints.windows -match "\.ps1$") -Message "$($workflow.id) Windows entry point should be a ps1 script."
        Assert-True -Condition ([string]$workflow.entryPoints.linux -match "\.linux\.sh$") -Message "$($workflow.id) Linux entry point should be a linux.sh wrapper."
        Assert-True -Condition ([string]$workflow.entryPoints.macos -match "\.macos\.sh$") -Message "$($workflow.id) macOS entry point should be a macos.sh wrapper."
    }

    $defaults = Get-Content -LiteralPath (Join-Path $repoRoot "config/agent-cli-surface-defaults.json") -Raw
    Assert-True -Condition ($defaults -notmatch '\{TempDir\}\\') -Message "Shared CLI templates must not append Windows-only separators to TempDir."
    $agentHarness = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/test-agent-cli-surface-models.ps1") -Raw
    Assert-True -Condition ($agentHarness -match "Resolve-ExternalCommand") -Message "The shared agent harness should use OS-aware command resolution."
    foreach ($pythonWrapper in @("discover-capability-availability.ps1", "invoke-local-text-capability.ps1", "invoke-local-image-capability.ps1")) {
        $wrapperText = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/$pythonWrapper") -Raw
        Assert-True -Condition ($wrapperText -match "Resolve-Python3Command") -Message "$pythonWrapper should reject inaccessible interpreter aliases through shared resolution."
    }
}


Invoke-PackTest "release packaging scripts define archives, checksums, and sanitized dry runs" {
    $consumerPython = Get-Command python -ErrorAction Stop
    $consumerOutput = @(& $consumerPython.Source (Join-Path $PSScriptRoot "test-user-package-extraction.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Consumer archive extraction must reject unsafe inputs: $($consumerOutput -join ' ')"
    $psScriptPath = Join-Path $repoRoot "scripts/build-release-package.ps1"
    $linuxScriptPath = Join-Path $repoRoot "scripts/build-release-package.linux.sh"
    $macScriptPath = Join-Path $repoRoot "scripts/build-release-package.macos.sh"
    $sharedScriptPath = Join-Path $repoRoot "scripts/build-release-package.shared.sh"
    $releaseDocPath = Join-Path $repoRoot "docs/release.md"
    $gitignorePath = Join-Path $repoRoot ".gitignore"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $psScriptPath) -Message "PowerShell release packager should exist."
    Assert-True -Condition (Test-Path -LiteralPath $linuxScriptPath) -Message "Linux release packager wrapper should exist."
    Assert-True -Condition (Test-Path -LiteralPath $macScriptPath) -Message "macOS release packager wrapper should exist."
    Assert-True -Condition (Test-Path -LiteralPath $sharedScriptPath) -Message "Shared release packager should exist."

    $result = Invoke-CommandCapture -FilePath $psScriptPath -Arguments @("-Version", "0.3.0", "-DryRun", "-AllowDirty")
    Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "PowerShell release packager dry run should succeed."
    Assert-True -Condition ($result.Output -match "Release package plan") -Message "Dry run should print a release package plan."
    Assert-True -Condition ($result.Output -match "haven-42-0\.3\.0\.zip") -Message "Dry run should use the Haven 42 Windows archive name."
    Assert-True -Condition ($result.Output -match "\.sha256") -Message "Dry run should name a checksum file."
    Assert-True -Condition ($result.Output -match "Excluded: \.git, \.vscode, runtime-validation-output, dist, local configs") -Message "Dry run should explain excluded local files."

    $psScript = Get-Content -LiteralPath $psScriptPath -Raw
    $sharedScript = Get-Content -LiteralPath $sharedScriptPath -Raw
    $releaseDoc = Get-Content -LiteralPath $releaseDocPath -Raw
    $gitignore = Get-Content -LiteralPath $gitignorePath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw

    Assert-True -Condition ($psScript.Contains('git -C $repoRoot ls-files')) -Message "PowerShell packager should package tracked files."
    Assert-True -Condition ($psScript -match "Compress-Archive") -Message "PowerShell packager should create a zip archive."
    Assert-True -Condition ($psScript -match "Get-FileHash") -Message "PowerShell packager should create a SHA-256 checksum."
    Assert-True -Condition ($psScript -match "config\\.local") -Message "PowerShell packager should exclude local config files."
    Assert-True -Condition ($psScript -match "runtime-validation-output") -Message "PowerShell packager should exclude runtime validation output."
    Assert-True -Condition ($psScript -match "AllowDirty") -Message "PowerShell packager should require an explicit dirty-tree override."
    Assert-True -Condition ($sharedScript -match "tar -C") -Message "Shared packager should create a tar.gz archive."
    Assert-True -Condition ($sharedScript -match "sha256sum") -Message "Shared packager should support sha256sum."
    Assert-True -Condition ($sharedScript -match "shasum -a 256") -Message "Shared packager should support macOS shasum."
    Assert-True -Condition ($sharedScript -notmatch "mapfile") -Message "Shared packager should avoid Bash 4-only mapfile for macOS compatibility."
    Assert-True -Condition ($sharedScript -match "config\\.local") -Message "Shared packager should exclude local config files."
    Assert-True -Condition ($sharedScript -match "runtime-validation-output") -Message "Shared packager should exclude runtime validation output."
    Assert-True -Condition ($releaseDoc -match "Build Release Artifacts") -Message "Release docs should explain artifact creation."
    Assert-True -Condition ($releaseDoc -match "Milestone 19 Completion Basis") -Message "Release docs should record the current Milestone 19 completion basis."
    Assert-True -Condition ($releaseDoc -match "config/evidence-catalog\.tsv") -Message "Release docs should cite evidence catalog for Milestone 19."
    Assert-True -Condition ($releaseDoc -match "complete for the promoted supported-surface set") -Message "Release docs should record supported-surface Milestone 19 completion."
    Assert-True -Condition ($releaseDoc -match "Verify Checksums") -Message "Release docs should explain checksum verification."
    Assert-True -Condition ($releaseDoc -match "build-release-package") -Message "Release docs should mention packaging scripts."
    Assert-True -Condition ($releaseDoc -match "GitHub Release") -Message "Release docs should explain GitHub release uploads."
    Assert-True -Condition ($roadmap -match "\| Milestone 19: Installer Profiles, Evidence Catalog, And Release Packaging \| Complete \|") -Message "Roadmap should mark Milestone 19 complete for supported-surface parity."
    Assert-True -Condition ($roadmap -match "Future candidate expansion") -Message "Roadmap should preserve non-supported surface expansion separately."
    Assert-True -Condition ($todo -match "\[x\] Complete Milestone 19 installer profiles, evidence catalog, and release packaging exit criteria for the promoted Aider and OpenCode surface set") -Message "TODO should record the promoted-surface Milestone 19 completion boundary."
    Assert-True -Condition ($todo -match "\[x\] Complete Milestone 19 install/configure/health parity for evidence-backed CLI adapters") -Message "TODO should record completed adapter parity without promoting blocked surfaces."
    Assert-True -Condition ($todo -match "Solution Architecture Review Backlog") -Message "TODO should keep future surface profile work in the architecture backlog."
    Assert-True -Condition ($todo -match "\[ \] Add future surface-specific profile generation after non-Continue validation") -Message "TODO should keep future surface-specific profile generation pending."
    Assert-True -Condition ((Get-Content -LiteralPath $gitignorePath) -contains "dist/") -Message "dist output should be ignored."
    Assert-True -Condition ((Get-Content -LiteralPath $gitignorePath) -contains ".env") -Message "Default environment files should be ignored."
    Assert-True -Condition ((Get-Content -LiteralPath $gitignorePath) -contains ".env.*") -Message "Environment-file variants should be ignored."
    Assert-True -Condition ((Get-Content -LiteralPath $gitignorePath) -contains "!.env.example") -Message "A sanitized environment example should remain admissible."
    Assert-True -Condition ((Get-Content -LiteralPath $gitignorePath) -contains ".privacy-rewrite-backup/") -Message "Local privacy rewrite backups should be ignored repository-wide."
}

Invoke-PackTest "standalone local LLM IDE package is narrow and safe" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for coding-tools package validation."
    $output = @(& $python.Source (Join-Path $repoRoot "packages/local-llm-ide/test_package.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "The standalone IDE package tests should pass."
    Assert-True -Condition (($output -join "`n") -match "27 checks") -Message "The IDE package must omit Continue project configuration while retaining its narrow file set, preview-first writes, backups, local endpoint policy, reproducible archive, native wrapper smoke, and integrity tests."
}
Invoke-PackTest "evidence catalog has valid schema and sanitized links" {
    $catalogPath = Join-Path $repoRoot "config/evidence-catalog.tsv"
    $docPath = Join-Path $repoRoot "docs/evidence-catalog.md"
    $allowedStatuses = @(
        "candidate-only",
        "plan-review-candidate",
        "plan-validated",
        "review-validated",
        "read-only-tool-validated",
        "read-only-cli-validated",
        "write-smoke-validated",
        "approved-write-ready",
        "static-validated",
        "validated-by-tests",
        "partial-pass",
        "failed-validation"
    )

    Assert-True -Condition (Test-Path -LiteralPath $catalogPath) -Message "Evidence catalog should exist."
    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Evidence catalog docs should exist."

    $lines = Get-Content -LiteralPath $catalogPath | Where-Object { $_.Trim().Length -gt 0 }
    Assert-True -Condition ($lines.Count -gt 1) -Message "Evidence catalog should include rows."
    Assert-Equal -Actual $lines[0] -Expected "schema_version`tarea`tsubject`tsurface`tsurface_version`tprovider`tos`tmodel`toperation`tvalidation_mode`tstatus`tevidence`tnotes" -Message "Evidence catalog header changed."

    $seenApprovedWrite = $false
    $seenCandidateOnly = $false
    $seenReadOnly = $false

    foreach ($line in $lines[1..($lines.Count - 1)]) {
        $parts = $line -split "`t", 13
        Assert-Equal -Actual $parts.Count -Expected 13 -Message "Evidence catalog row should have thirteen tab-delimited columns: $line"

        foreach ($part in $parts) {
            Assert-True -Condition ($part.Trim().Length -gt 0) -Message "Evidence catalog row contains an empty field: $line"
        }

        Assert-Equal -Actual $parts[0] -Expected "2" -Message "Evidence catalog rows should use schema version 2."
        $status = $parts[10]
        $evidence = $parts[11]
        Assert-True -Condition ($status -in $allowedStatuses) -Message "Evidence catalog row has unsupported status: $line"
        Assert-True -Condition ($evidence -notmatch "^[A-Za-z]:|^/|\\") -Message "Evidence path should be repository-relative: $line"
        Assert-True -Condition ($evidence -notmatch "\.\.") -Message "Evidence path should not traverse directories: $line"
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $evidence)) -Message "Evidence path should exist: $evidence"
        Assert-True -Condition ($line -notmatch "\b(10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3})\b|localhost|itama|Users\\|OneDrive|customer|token|secret") -Message "Evidence catalog row should stay sanitized: $line"

        if ($status -eq "approved-write-ready") { $seenApprovedWrite = $true }
        if ($status -eq "candidate-only") { $seenCandidateOnly = $true }
        if ($status -eq "read-only-tool-validated") { $seenReadOnly = $true }
    }

    Assert-True -Condition $seenApprovedWrite -Message "Evidence catalog should include approved-write-ready evidence."
    Assert-True -Condition $seenCandidateOnly -Message "Evidence catalog should include candidate-only evidence."
    Assert-True -Condition $seenReadOnly -Message "Evidence catalog should include read-only tool evidence."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $contractPath = Join-Path $repoRoot "config/capability-evidence-contract.json"
    Assert-True -Condition (Test-Path -LiteralPath $contractPath) -Message "Capability Evidence Contract should exist."
    $contract = Get-Content -LiteralPath $contractPath -Raw | ConvertFrom-Json
    Assert-Equal -Actual $contract.schemaVersion -Expected 2 -Message "Capability Evidence Contract should be version 2."
    Assert-True -Condition (-not $contract.aggregation.allowCrossSurfaceInheritance) -Message "Contract should prohibit cross-surface inheritance."
    Assert-True -Condition (-not $contract.aggregation.allowCrossOperationInheritance) -Message "Contract should prohibit cross-operation inheritance."
    Assert-True -Condition ($contract.aggregation.retainAllEvidencePaths) -Message "Contract should retain provenance."
    Assert-Equal -Actual $contract.pageRegistry -Expected "config/evidence-page-registry.json" -Message "Contract should name the generated evidence page registry."
    Assert-True -Condition (-not $contract.futureAutomaticUpdateInput.activatesUpdates) -Message "Evidence registry must not activate updates."
    Assert-True -Condition ($doc -match "config/evidence-catalog\.tsv") -Message "Evidence catalog docs should reference the TSV file."
    Assert-True -Condition ($doc -match "approved-write-ready") -Message "Evidence catalog docs should define approved-write-ready."
    Assert-True -Condition ($doc -match "Capability Evidence Contract v2") -Message "Evidence catalog docs should explain contract v2."

    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for evidence page validation."
    $generatorOutput = @(& $python.Source (Join-Path $repoRoot "scripts/generate-evidence-wiki-pages.py") --check 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Generated evidence pages and registry should match the catalog: $($generatorOutput -join ' ')"
}
Invoke-PackTest "model recommendation catalog has valid schema" {
    $catalogPath = Join-Path $repoRoot "config/model-recommendations.tsv"
    $rows = Get-Content -LiteralPath $catalogPath | Where-Object { $_ -and -not $_.StartsWith("#") }
    $allowedTiers = @("High", "Medium", "Low")
    $fallbacks = @{}

    foreach ($row in $rows) {
        $parts = $row -split "\|", 5
        Assert-Equal -Actual $parts.Count -Expected 5 -Message "Catalog row should have five pipe-delimited columns: $row"
        Assert-True -Condition ($parts[0] -in $allowedTiers) -Message "Catalog row has an unsupported tier: $row"
        Assert-True -Condition ($parts[3].Trim().Length -gt 0) -Message "Catalog row must include recommended use: $row"
        Assert-True -Condition ($parts[4].Trim().Length -gt 0) -Message "Catalog row must include validation note: $row"

        if ($parts[1]) {
            try {
                [regex]::new($parts[1]) | Out-Null
            }
            catch {
                throw "Catalog row has invalid regex pattern '$($parts[1])'."
            }
        } else {
            Assert-True -Condition ($parts[2].Trim().Length -gt 0) -Message "Fallback row must include fallback model: $row"
            Assert-True -Condition ($parts[2] -notmatch "\s+or\s+") -Message "Fallback model must be one concrete model value: $row"
            $fallbacks[$parts[0]] = $true
        }
    }

    foreach ($tier in $allowedTiers) {
        Assert-True -Condition $fallbacks.ContainsKey($tier) -Message "Catalog must include a fallback row for $tier."
    }

    $catalogText = Get-Content -LiteralPath $catalogPath -Raw
    Assert-True -Condition ($catalogText -match "simple-hardware default") -Message "Catalog should include the simple-hardware profile model."
    Assert-True -Condition ($catalogText -notmatch "rejected starter model") -Message "Catalog should avoid rejected starter-model guidance."
}

Invoke-PackTest "model fit catalog defines explicit memory assumptions" {
    $catalogPath = Join-Path $repoRoot "config/model-fit-profiles.json"
    $catalog = Get-Content -LiteralPath $catalogPath -Raw | ConvertFrom-Json
    Assert-Equal -Actual $catalog.schemaVersion -Expected 1 -Message "Model fit catalog should use schema version 1."
    Assert-True -Condition ($catalog.defaults.contextTargetTokens -ge 1024) -Message "Model fit catalog should define a usable default context target."
    Assert-True -Condition ($catalog.defaults.memoryReserveGb -gt 0) -Message "Model fit catalog should define a positive memory reserve."
    Assert-True -Condition ($catalog.profiles.Count -ge 1) -Message "Model fit catalog should include curated profiles."
    foreach ($profile in $catalog.profiles) {
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($profile.matchPattern)) -Message "Each fit profile should define a match pattern."
        Assert-True -Condition ($profile.estimatedWeightsGb -gt 0) -Message "Each fit profile should define estimated weight memory."
        Assert-True -Condition ($profile.baselineContextTokens -gt 0 -and $profile.kvCacheGbAtBaseline -gt 0) -Message "Each fit profile should define context-sensitive cache assumptions."
        Assert-True -Condition ($profile.runtimeOverheadGb -gt 0) -Message "Each fit profile should define runtime overhead."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($profile.quantizationAssumption)) -Message "Each fit profile should disclose its quantization assumption."
        Assert-True -Condition ($profile.architecture -in @("dense", "mixture-of-experts")) -Message "Each fit profile should identify its architecture class."
    }
}

Invoke-PackTest "committed config uses a starter sample model" {
    $configPath = Join-Path $repoRoot ".continue/config.yaml"
    $config = Get-Content -LiteralPath $configPath -Raw

    Assert-True -Condition ($config -match "model: qwen3\.5:9b") -Message "Committed config should use the validated WRITE SAFE starter candidate."
    Assert-True -Condition ($config -notmatch "model: qwen3-coder:30b") -Message "Committed config should not require the high-resource sample model."
}

Invoke-PackTest "MLX model recommendation catalog has valid schema" {
    $catalogPath = Join-Path $repoRoot "config/model-recommendations.mlx.tsv"
    $rows = Get-Content -LiteralPath $catalogPath | Where-Object { $_ -and -not $_.StartsWith("#") }
    $allowedTiers = @("High", "Medium", "Low")
    $seenTiers = @{}

    foreach ($row in $rows) {
        $parts = $row -split "\|", 4
        Assert-Equal -Actual $parts.Count -Expected 4 -Message "MLX catalog row should have four pipe-delimited columns: $row"
        Assert-True -Condition ($parts[0] -in $allowedTiers) -Message "MLX catalog row has an unsupported tier: $row"
        Assert-True -Condition ($parts[1].Trim().Length -gt 0) -Message "MLX catalog row must include a recommended model: $row"
        Assert-True -Condition ($parts[2].Trim().Length -gt 0) -Message "MLX catalog row must include recommended use: $row"
        Assert-True -Condition ($parts[3].Trim().Length -gt 0) -Message "MLX catalog row must include validation note: $row"
        $seenTiers[$parts[0]] = $true
    }

    foreach ($tier in $allowedTiers) {
        Assert-True -Condition $seenTiers.ContainsKey($tier) -Message "MLX catalog must include a row for $tier."
    }
}

Invoke-PackTest "hardware profile scripts report CPU architecture" {
    $scriptNames = @(
        "get-local-model-profile.windows.ps1",
        "get-local-model-profile.linux.sh",
        "get-local-model-profile.macos.sh"
    )

    foreach ($scriptName in $scriptNames) {
        $scriptPath = Join-Path $repoRoot "scripts/$scriptName"
        $content = Get-Content -LiteralPath $scriptPath -Raw

        Assert-True -Condition ($content -match "CpuArchitecture") -Message "$scriptName should include CpuArchitecture in JSON output."
        Assert-True -Condition ($content -match "Architecture:") -Message "$scriptName should include Architecture in text output."
    }

    if ($IsWindows) {
        $windowsProfilePath = Join-Path $repoRoot "scripts/get-local-model-profile.windows.ps1"
        $windowsProfileSource = Get-Content -LiteralPath $windowsProfilePath -Raw
        Assert-True -Condition ($windowsProfileSource -match 'Windows display class registry') -Message "Windows GPU profiling should retain the bounded non-admin display-class fallback."
        Assert-True -Condition ($windowsProfileSource -match 'remote display\|indirect display\|basic display') -Message "Windows GPU profiling should exclude virtual and generic display adapters from the fallback."
        Assert-True -Condition ($windowsProfileSource -match 'Arc\\b\.\*\\b\[AB\]\\d\{3\}') -Message "Windows GPU profiling should distinguish discrete Intel Arc cards from integrated Intel graphics."
        Assert-True -Condition ($windowsProfileSource -match '\$displayClassProfiles\s*=\s*@\(Get-WindowsDisplayClassGpuProfiles\)') -Message "Windows PowerShell 5.1 should preserve a single display-class GPU as a one-item collection."
        Assert-True -Condition ($windowsProfileSource -match '\$nvidiaProfiles\s*=\s*@\(Get-NvidiaGpuProfiles\)') -Message "Windows PowerShell 5.1 should preserve a single NVIDIA GPU as a one-item collection."
        Assert-True -Condition ($windowsProfileSource -match '\$rocmProfiles\s*=\s*@\(Get-RocmGpuProfiles\)') -Message "Windows PowerShell 5.1 should preserve a single AMD GPU as a one-item collection."
        # A PowerShell script invocation does not reset LASTEXITCODE. Run the
        # profile in a child process so an earlier native-command failure
        # cannot be mistaken for a hardware-profile failure.
        $profileResult = Invoke-CommandCapture -FilePath $windowsProfilePath -Arguments @("-AsJson")
        Assert-Equal -Actual $profileResult.ExitCode -Expected 0 -Message "Windows hardware profile JSON should be generated successfully."
        $profile = $profileResult.Output | ConvertFrom-Json
        foreach ($gpu in @($profile.Gpus)) {
            Assert-True -Condition ($gpu.Name.Length -le 256) -Message "Windows GPU labels must remain bounded."
            Assert-True -Condition ($gpu.Name -notmatch '[\u0000-\u001F\u007F\uFFFD]') -Message "Windows GPU labels must not expose registry control or invalid-decoding characters."
        }
    }
}

Invoke-PackTest "first-party text files end with exactly one newline" {
    $editorConfigPath = Join-Path $repoRoot ".editorconfig"
    Assert-True -Condition (Test-Path -LiteralPath $editorConfigPath -PathType Leaf) -Message ".editorconfig should define the final-newline contract."
    $editorConfig = Get-Content -LiteralPath $editorConfigPath -Raw
    Assert-True -Condition ($editorConfig -match '(?m)^insert_final_newline = true\r?$') -Message ".editorconfig should require a final newline."

    $textExtensions = @(".cfg", ".css", ".html", ".ini", ".js", ".json", ".md", ".mjs", ".ps1", ".py", ".sh", ".toml", ".tsv", ".txt", ".yaml", ".yml")
    $firstPartyFiles = @(& git -C $repoRoot ls-files --cached --others --exclude-standard)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "First-party file discovery should succeed."
    foreach ($relativePath in $firstPartyFiles) {
        if ($relativePath -like "package/licenses/*") {
            continue
        }
        if ($textExtensions -notcontains [System.IO.Path]::GetExtension($relativePath).ToLowerInvariant()) {
            continue
        }

        $absolutePath = Join-Path $repoRoot $relativePath
        if (-not (Test-Path -LiteralPath $absolutePath -PathType Leaf)) {
            continue
        }
        $content = [System.IO.File]::ReadAllText($absolutePath)
        Assert-True -Condition ($content.EndsWith("`n")) -Message "$relativePath should end with a newline."
        Assert-True -Condition ($content -notmatch '(\r?\n){2}$') -Message "$relativePath should not contain trailing blank lines."
    }
}

Invoke-PackTest "macOS hardware profile reports MLX separately from Ollama" {
    $scriptPath = Join-Path $repoRoot "scripts/get-local-model-profile.macos.sh"
    $content = Get-Content -LiteralPath $scriptPath -Raw

    Assert-True -Condition ($content -match "MlxStatus") -Message "macOS profile JSON output should include MlxStatus."
    Assert-True -Condition ($content -match "MlxTools") -Message "macOS profile JSON output should include MlxTools."
    Assert-True -Condition ($content -match "MLX tooling:") -Message "macOS profile text output should include MLX tooling status."
    Assert-True -Condition ($content -match "MlxRecommendation") -Message "macOS profile JSON output should include MlxRecommendation."
    Assert-True -Condition ($content -match "MLX recommendation:") -Message "macOS profile text output should include MLX recommendation."
    Assert-True -Condition ($content -match "mlx_lm\.server") -Message "macOS profile should look for MLX server tooling."
    Assert-True -Condition ($content -match "model-recommendations\.mlx\.tsv") -Message "macOS profile should use the separate MLX catalog."
    Assert-True -Condition ($content -match "OllamaModels") -Message "macOS profile should keep Ollama models as a separate output."
}

Invoke-PackTest "Linux hardware profile reports ARM platform notes" {
    $scriptPath = Join-Path $repoRoot "scripts/get-local-model-profile.linux.sh"
    $content = Get-Content -LiteralPath $scriptPath -Raw

    Assert-True -Condition ($content -match "PlatformNotes") -Message "Linux profile JSON output should include PlatformNotes."
    Assert-True -Condition ($content -match "Platform notes:") -Message "Linux profile text output should include Platform notes."
    Assert-True -Condition ($content -match "nv_tegra_release") -Message "Linux profile should look for NVIDIA Tegra release indicators."
    Assert-True -Condition ($content -match "jetson\|tegra\|nvidia") -Message "Linux profile should look for Jetson or Tegra device-tree indicators."
    Assert-True -Condition ($content -match "ARM Linux detected") -Message "Linux profile should add conservative notes for ARM Linux."
    Assert-True -Condition ($content -match "GPU_DETECTION_TOOLS") -Message "Linux profile should track optional GPU detection tools."
    Assert-True -Condition ($content -match "Linux GPU detection is limited") -Message "Linux profile should warn when optional GPU detection tools are missing."
    Assert-True -Condition ($content -match "no GPU was detected") -Message "Linux profile should warn when tools are present but no GPU is detected."
    Assert-True -Condition ($content -match "detect_container_context") -Message "Linux profile should detect common container contexts."
    Assert-True -Condition ($content -match "Container or LXC-style environment detected") -Message "Linux profile should warn when container context is detected."
}

Invoke-PackTest "compatibility docs include cloud and container smoke tests" {
    $docPath = Join-Path $repoRoot "docs/compatibility.md"
    $content = Get-Content -LiteralPath $docPath -Raw

    Assert-True -Condition ($content -match "Recommended enterprise/cloud smoke test") -Message "Compatibility docs should include enterprise/cloud smoke-test guidance."
    Assert-True -Condition ($content -match "Recommended container smoke test") -Message "Compatibility docs should include container smoke-test guidance."
    Assert-True -Condition ($content -match "get-local-model-profile\.linux\.sh") -Message "Compatibility smoke tests should reference the Linux hardware profile helper."
}

Invoke-PackTest "editor compatibility docs cover config and tool validation" {
    $docPath = Join-Path $repoRoot "docs/editor-compatibility.md"
    $setupDocPath = Join-Path $repoRoot "docs/vscode-continue-setup.md"
    $evidencePath = Join-Path $repoRoot "examples/editor-surface-validation.md"
    $content = Get-Content -LiteralPath $docPath -Raw
    $setupDoc = Get-Content -LiteralPath $setupDocPath -Raw
    $evidence = Get-Content -LiteralPath $evidencePath -Raw

    Assert-True -Condition (Test-Path -LiteralPath $setupDocPath) -Message "VS Code setup guide should exist."
    Assert-True -Condition ($setupDoc -match "-GlobalConfig") -Message "VS Code setup guide should document global config generation."
    Assert-True -Condition ($setupDoc -match "Continue Agent write test passed") -Message "VS Code setup guide should include a controlled write test."
    Assert-True -Condition ($setupDoc -match "Duplicate rules") -Message "VS Code setup guide should explain duplicate-rule prevention."
    Assert-True -Condition ($setupDoc -match "TOOLS_UNAVAILABLE") -Message "VS Code setup guide should include a read-tool failure signal."
    Assert-True -Condition ($setupDoc -match "install-continue-pack\.macos\.sh") -Message "VS Code setup guide should include the native macOS installer."
    Assert-True -Condition ($setupDoc -match "~/.continue/config\.yaml") -Message "VS Code setup guide should document the macOS Continue config path."
    Assert-True -Condition ($setupDoc -match "generate-sample-repositories\.macos\.sh") -Message "VS Code setup guide should provide a disposable macOS sample path."
    Assert-True -Condition ($setupDoc -match "--mlx-config") -Message "VS Code setup guide should include the MLX installer route."
    Assert-True -Condition ($content -match "VS Code") -Message "Editor compatibility docs should cover VS Code."
    Assert-True -Condition ($content -match "VSCodium") -Message "Editor compatibility docs should cover VSCodium."
    Assert-True -Condition ($content -match "project-local") -Message "Editor compatibility docs should explain project-local config."
    Assert-True -Condition ($content -match "Duplicate rule") -Message "Editor compatibility docs should cover duplicate rules."
    Assert-True -Condition ($content -match "Agent mode") -Message "Editor compatibility docs should cover Agent mode."
    Assert-True -Condition ($content -like "*npx -y @continuedev/cli@1.5.47 --config .continue/config.yaml*") -Message "Editor compatibility docs should include the exact validated CLI fallback command."
    Assert-True -Condition ($content -match "Terminal Preflight Checks") -Message "Editor compatibility docs should include terminal preflight checks."
    Assert-True -Condition ($content -match "examples/editor-surface-validation.md") -Message "Editor compatibility docs should reference sanitized evidence."
    Assert-True -Condition ($evidence -match "Editor Surface Validation Evidence") -Message "Editor evidence should have the expected title."
    Assert-True -Condition ($evidence -match "VS Code-compatible build") -Message "Editor evidence should record VS Code-compatible detection."
    Assert-True -Condition ($evidence -match "VSCodium") -Message "Editor evidence should record VSCodium detection."
    Assert-True -Condition ($evidence -match "Read-only tool validated") -Message "Editor evidence should record VS Code-compatible read-only validation."
    Assert-True -Condition ($evidence -match "qwen3-coder:30b") -Message "Editor evidence should record the validated model."
    Assert-True -Condition ($evidence -match "Do not mark approved-write ready") -Message "Editor evidence should avoid overstating write readiness."
    Assert-True -Condition ($evidence -match "VSCodium Agent Tool Test") -Message "Editor evidence should include VSCodium Agent test results."
    Assert-True -Condition ($evidence -match "<function=ls>") -Message "Editor evidence should record the VSCodium tool-call markup failure."
    Assert-True -Condition ($evidence -match "Controlled Retest") -Message "Editor evidence should record the VSCodium controlled retest."
    Assert-True -Condition ($evidence -match "Ollama Qwen Coder") -Message "Editor evidence should record the VSCodium retest model label."
    Assert-True -Condition ($evidence -match "Continue listed files in \.") -Message "Editor evidence should record successful VSCodium tool execution."
    Assert-True -Condition ($evidence -match "model connection error") -Message "Editor evidence should record CLI connection failure safely."
    Assert-True -Condition ($evidence -match "Duplicate-Rule Warning Check") -Message "Editor evidence should record duplicate-rule warning validation."
    Assert-True -Condition ($evidence -match "No duplicate-rule warnings observed") -Message "Editor evidence should record clean duplicate-rule status."
}

Invoke-PackTest "model tool-use validation docs define evidence workflow" {
    $docPath = Join-Path $repoRoot "docs/model-tool-use-validation.md"
    $localAgentTestingPath = Join-Path $repoRoot "docs/local-agent-model-testing.md"
    $templatePath = Join-Path $repoRoot "examples/model-tool-use-validation.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Model tool-use validation doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $localAgentTestingPath) -Message "Local Agent model testing doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $templatePath) -Message "Model tool-use evidence template should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $localAgentTesting = Get-Content -LiteralPath $localAgentTestingPath -Raw
    $template = Get-Content -LiteralPath $templatePath -Raw

    Assert-True -Condition ($doc -match "Candidate") -Message "Validation doc should define candidate status."
    Assert-True -Condition ($doc -match "Read-only tool validated") -Message "Validation doc should define read-only tool validated status."
    Assert-True -Condition ($doc -match "read-only listing only") -Message "Validation doc should define read-only listing only status."
    Assert-True -Condition ($doc -match "Approved-write ready") -Message "Validation doc should define approved-write ready status."
    Assert-True -Condition ($doc -match "raw JSON") -Message "Validation doc should explain raw JSON tool-call failure."
    Assert-True -Condition ($doc -match "read file contents") -Message "Validation doc should require file-content reading for implementation workflows."
    Assert-True -Condition ($doc -match "READ_TOOLS_UNAVAILABLE") -Message "Validation doc should document the read-tools unavailable signal."
    Assert-True -Condition ($doc -match "WRITE_NOT_APPLIED") -Message "Validation doc should document the write-not-applied signal."
    Assert-True -Condition ($doc -match "PATH_AMBIGUOUS") -Message "Validation doc should document ambiguous target path handling."
    Assert-True -Condition ($doc -match "WORKSPACE_UNAVAILABLE") -Message "Validation doc should document workspace discovery failure handling."
    Assert-True -Condition ($doc -match "APPLY_TARGET_MISMATCH") -Message "Validation doc should document apply target mismatch handling."
    Assert-True -Condition ($doc -match "create_new_file") -Message "Validation doc should cover disabling create_new_file during existing-file write validation."
    Assert-True -Condition ($doc -match "DUPLICATE_APPROVALS") -Message "Validation doc should document duplicate approval handling."
    Assert-True -Condition ($doc -match "DUPLICATE_CONTENT") -Message "Validation doc should document duplicate content handling."
    Assert-True -Condition ($doc -match "edit_file") -Message "Validation doc should explain printed edit-call text without a diff."
    Assert-True -Condition ($doc -match "Validation labels must match the evidence") -Message "Validation doc should require status/failure consistency."
    Assert-True -Condition ($doc -match "opened repository root or current folder") -Message "Validation doc should require current-folder path resolution."
    Assert-True -Condition ($doc -match "external shell or git check") -Message "Validation doc should require external write verification."
    Assert-True -Condition ($doc -match "Test-Path") -Message "Validation doc should include Windows external file verification."
    Assert-True -Condition ($doc -match "test -f") -Message "Validation doc should include Linux/macOS external file verification."
    Assert-True -Condition ($doc -match "active shell and operating system") -Message "Validation doc should require platform-aware command use."
    Assert-True -Condition ($doc -match "continue-agent-write-test\.md") -Message "Validation doc should include the approved-write smoke test file."
    Assert-True -Condition ($doc -match "I can't directly edit files") -Message "Validation doc should cover refusal-to-edit failure mode."
    Assert-True -Condition ($doc -match "examples/model-tool-use-validation.md") -Message "Validation doc should reference the evidence template."
    Assert-True -Condition ($doc -match "Do not record") -Message "Validation doc should include sanitization rules."
    Assert-True -Condition ($doc -match "docs/local-agent-model-testing.md") -Message "Validation doc should reference automated local model preflight."

    Assert-True -Condition ($localAgentTesting -match "pull candidate Ollama models") -Message "Local Agent testing doc should describe model pulling."
    Assert-True -Condition ($localAgentTesting -match "load a model") -Message "Local Agent testing doc should describe model loading."
    Assert-True -Condition ($localAgentTesting -match "unload a model") -Message "Local Agent testing doc should describe model unloading."
    Assert-True -Condition ($localAgentTesting -match "tool-call behavior") -Message "Local Agent testing doc should describe tool-call checks."
    Assert-True -Condition ($localAgentTesting -match "exact-content output") -Message "Local Agent testing doc should describe exact output checks."
    Assert-True -Condition ($localAgentTesting -match "does not replace Continue UI Apply validation") -Message "Local Agent testing doc should keep manual Apply validation boundary."
    Assert-True -Condition ($localAgentTesting -match "MODEL_DOES_NOT_SUPPORT_TOOLS") -Message "Local Agent testing doc should list model tool support failure."
    Assert-True -Condition ($localAgentTesting -match "THINK_TAG_LEAK") -Message "Local Agent testing doc should list reasoning tag leak failure."
    Assert-True -Condition ($localAgentTesting -match "runtime-validation-output") -Message "Local Agent testing doc should document report output."
    Assert-True -Condition ($doc -match "model lanes") -Message "Validation doc should explain model lanes role boundaries."

    Assert-True -Condition ($template -match "Model Tool-Use Validation Evidence") -Message "Evidence template should have the expected title."
    Assert-True -Condition ($template -match "Read-only listing only") -Message "Evidence template should include read-only listing only status."
    Assert-True -Condition ($template -match "Failure signal") -Message "Evidence template should record failure signals."
    Assert-True -Condition ($template -match "Provider: Ollama") -Message "Evidence template should record provider."
    Assert-True -Condition ($template -match "Editor surface") -Message "Evidence template should record editor surface."
    Assert-True -Condition ($template -match "MCP state") -Message "Evidence template should record MCP state."
    Assert-True -Condition ($template -match "Read-content tool execution") -Message "Evidence template should record read-content validation."
    Assert-True -Condition ($template -match "Path resolution and current-folder behavior") -Message "Evidence template should record current-folder path validation."
    Assert-True -Condition ($template -match "Workspace discovery with no active file") -Message "Evidence template should record no-active-file workspace discovery validation."
    Assert-True -Condition ($template -match "Apply target alignment") -Message "Evidence template should record apply target alignment validation."
    Assert-True -Condition ($template -match "Duplicate approval guard") -Message "Evidence template should include duplicate approval guard testing."
    Assert-True -Condition ($template -match "DUPLICATE_APPROVALS") -Message "Evidence template should record duplicate approval failure signals."
    Assert-True -Condition ($template -match "External write verification") -Message "Evidence template should require external write verification for write tests."
    Assert-True -Condition ($template -match "Platform-aware command use") -Message "Evidence template should record platform-aware command validation."
    Assert-True -Condition ($template -match "Sanitization Checklist") -Message "Evidence template should include sanitization checklist."
}

Invoke-PackTest "online model discovery docs preserve offline local-first defaults" {
    $docPath = Join-Path $repoRoot "docs/online-model-discovery.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $selectionPath = Join-Path $repoRoot "docs/local-model-selection.md"
    $agentTestingPath = Join-Path $repoRoot "docs/local-agent-model-testing.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Online model discovery doc should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $selection = Get-Content -LiteralPath $selectionPath -Raw
    $agentTesting = Get-Content -LiteralPath $agentTestingPath -Raw

    Assert-True -Condition ($doc -match "optional") -Message "Online discovery doc should mark discovery optional."
    Assert-True -Condition ($doc -match "candidate metadata only") -Message "Online discovery doc should keep normalized results candidate-only."
    Assert-True -Condition ($doc -match "default workflow stays offline") -Message "Online discovery doc should preserve offline default workflow."
    Assert-True -Condition ($doc -match "must not") -Message "Online discovery doc should define hard limits."
    Assert-True -Condition ($doc -match "Pull models automatically") -Message "Online discovery doc should prevent implicit model pulls."
    Assert-True -Condition ($doc -match "Mark a model as tool-safe") -Message "Online discovery doc should prevent false validation."
    Assert-True -Condition ($doc -match "private repository content") -Message "Online discovery doc should prohibit sending private context online."
    Assert-True -Condition ($doc -match "Approved-write ready") -Message "Online discovery doc should define validated status progression."
    Assert-True -Condition ($engineeringIndex -match "docs/online-model-discovery.md") -Message "Engineering index should link online discovery doc."
    Assert-True -Condition ($selection -match "docs/online-model-discovery.md") -Message "Local model selection should reference online discovery doc."
    Assert-True -Condition ($agentTesting -match "do not discover newer") -Message "Local Agent testing should distinguish testing from discovery."
}

Invoke-PackTest "multi-repository validation docs define sanitized evidence workflow" {
    $docPath = Join-Path $repoRoot "docs/multi-repository-validation.md"
    $runtimeOutputVerificationPath = Join-Path $repoRoot "docs/runtime-output-verification.md"
    $templatePath = Join-Path $repoRoot "examples/multi-repository-validation.md"
    $sampleEvidencePath = Join-Path $repoRoot "examples/sample-repository-factory-validation.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Multi-repository validation doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $runtimeOutputVerificationPath) -Message "Runtime output verification doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $templatePath) -Message "Multi-repository validation evidence template should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $runtimeOutputVerification = Get-Content -LiteralPath $runtimeOutputVerificationPath -Raw
    $template = Get-Content -LiteralPath $templatePath -Raw
    $sampleEvidence = Get-Content -LiteralPath $sampleEvidencePath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw

    Assert-True -Condition ($doc -match "Repository Categories") -Message "Multi-repository validation doc should define repository categories."
    Assert-True -Condition ($doc -match "Legacy \.NET") -Message "Multi-repository validation doc should cover legacy .NET repositories."
    Assert-True -Condition ($doc -match "Modern \.NET") -Message "Multi-repository validation doc should cover modern .NET repositories."
    Assert-True -Condition ($doc -match "Documentation or configuration pack") -Message "Multi-repository validation doc should cover documentation/config repositories."
    Assert-True -Condition ($doc -match "Frontend application") -Message "Multi-repository validation doc should cover frontend repositories."
    Assert-True -Condition ($doc -match "Script or tooling repository") -Message "Multi-repository validation doc should cover script/tooling repositories."
    Assert-True -Condition ($doc -match "clean git working tree") -Message "Multi-repository validation doc should require clean-tree validation."
    Assert-True -Condition ($doc -match "deterministic output verification") -Message "Multi-repository validation doc should require output verification."
    Assert-True -Condition ($doc -match "local sample repositories") -Message "Multi-repository validation doc should allow generated local samples."
    Assert-True -Condition ($doc -match "Milestone 13 Completion Basis") -Message "Multi-repository validation doc should define Milestone 13 completion basis."
    Assert-True -Condition ($doc -match "Generated samples are acceptable for the milestone coverage target") -Message "Multi-repository validation doc should allow generated samples to satisfy milestone coverage."
    Assert-True -Condition ($doc -match "examples/multi-repository-validation.md") -Message "Multi-repository validation doc should reference the evidence template."
    Assert-True -Condition ($doc -match "docs/runtime-output-verification.md") -Message "Multi-repository validation doc should reference runtime output verification."
    Assert-True -Condition ($doc -match "Do not record") -Message "Multi-repository validation doc should define sanitization limits."
    Assert-True -Condition ($doc -match "private repository names") -Message "Multi-repository validation doc should prohibit private repository names."
    Assert-True -Condition ($template -match "Multi-Repository Validation Evidence") -Message "Evidence template should have expected title."
    Assert-True -Condition ($template -match "Repository category") -Message "Evidence template should record repository category."
    Assert-True -Condition ($template -match "Clean git tree before validation") -Message "Evidence template should record clean-tree status."
    Assert-True -Condition ($template -match "Failure signals") -Message "Evidence template should record failure signals."
    Assert-True -Condition ($template -match "Sanitization Checklist") -Message "Evidence template should include sanitization checklist."
    Assert-True -Condition ($template -match "No private repository names") -Message "Evidence template should prohibit private repository names."
    foreach ($sample in @("python-api", "typescript-frontend", "node-service", "java-spring-api", "go-service", "rust-cli", "iac-terraform-kubernetes", "sql-migrations")) {
        Assert-True -Condition ($sampleEvidence -match [regex]::Escape($sample)) -Message "Sample evidence should support Milestone 13 category coverage for $sample."
    }
    Assert-True -Condition ($roadmap -match "Milestone 13: Broader Multi-Repository Validation \| Complete") -Message "Roadmap should mark Milestone 13 complete."
    Assert-True -Condition ($roadmap -match "future real-repository runs continue as evidence expansion") -Message "Roadmap should keep real repository validation as evidence expansion."
    Assert-True -Condition ($todo -match "\[x\] Complete Milestone 13 coverage") -Message "TODO should mark Milestone 13 coverage complete."
    Assert-True -Condition ($todo -match "Future Multi-Repository Evidence Expansion") -Message "TODO should keep future multi-repository expansion separate."
    Assert-True -Condition ($engineeringIndex -match "docs/multi-repository-validation.md") -Message "Engineering index should link multi-repository validation doc."
    Assert-True -Condition ($engineeringIndex -match "docs/runtime-output-verification.md") -Message "Engineering index should link runtime output verification doc."
    Assert-True -Condition ($engineeringIndex -match "examples/multi-repository-validation.md") -Message "Engineering index should link multi-repository validation template."
    Assert-True -Condition ($runtimeOutputVerification -match "filename") -Message "Runtime output verification doc should describe filename checks."
    Assert-True -Condition ($runtimeOutputVerification -match "unsafe mechanical migration patterns") -Message "Runtime output verification doc should describe unsafe migration checks."
    Assert-True -Condition ($runtimeOutputVerification -match "current-source verification") -Message "Runtime output verification doc should describe source verification qualifiers."
}



Invoke-PackTest "sample repository factory validation evidence is sanitized" {
    $evidencePath = Join-Path $repoRoot "examples/sample-repository-factory-validation.md"
    $docPath = Join-Path $repoRoot "docs/sample-repository-factory.md"
    $readmePath = Join-Path $repoRoot "README.md"

    Assert-True -Condition (Test-Path -LiteralPath $evidencePath) -Message "Sample factory validation evidence should exist."

    $evidence = Get-Content -LiteralPath $evidencePath -Raw
    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw

    Assert-True -Condition ($evidence -match "Sample Repository Factory Validation Evidence") -Message "Evidence should have expected title."
    Assert-True -Condition ($evidence -match "python-api") -Message "Evidence should include python-api sample."
    Assert-True -Condition ($evidence -match "typescript-frontend") -Message "Evidence should include typescript-frontend sample."
    foreach ($sample in @("node-service", "java-spring-api", "go-service", "rust-cli", "iac-terraform-kubernetes", "sql-migrations")) {
        Assert-True -Condition ($evidence -match [regex]::Escape($sample)) -Message "Evidence should include expanded generated category sample: $sample."
    }
    Assert-True -Condition ($evidence -match "Generated Category Expansion Validation") -Message "Evidence should record expanded generated category validation."
    Assert-True -Condition ($evidence -match "Runtime context generation") -Message "Evidence should mention runtime context generation."
    Assert-True -Condition ($evidence -match "does not prove model or editor Agent behavior") -Message "Evidence should avoid overstating Agent validation."
    Assert-True -Condition ($evidence -match "No private local paths") -Message "Evidence should include sanitization checklist."
    Assert-True -Condition ($doc -match "Expanded generated-category evidence") -Message "Sample factory docs should mention expanded generated-category evidence."
    Assert-True -Condition ($doc -match "examples/sample-repository-factory-validation\.md") -Message "Sample factory doc should link evidence."
    Assert-True -Condition ($engineeringIndex -match "examples/sample-repository-factory-validation\.md") -Message "Engineering index should link evidence."
}

Invoke-PackTest "sample repository factory docs define generated fixtures" {
    $docPath = Join-Path $repoRoot "docs/sample-repository-factory.md"
    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath (Join-Path $repoRoot "README.md") -Raw
    $roadmap = Get-Content -LiteralPath (Join-Path $repoRoot "ROADMAP.md") -Raw
    $todo = Get-Content -LiteralPath (Join-Path $repoRoot "TODO.md") -Raw
    $evidence = Get-Content -LiteralPath (Join-Path $repoRoot "examples/sample-repository-factory-validation.md") -Raw

    Assert-True -Condition ($doc -match "Milestone 16 Completion Basis") -Message "Sample factory doc should record Milestone 16 completion basis."
    Assert-True -Condition ($doc -match "examples/sample-repository-factory-validation\.md") -Message "Sample factory doc should link committed evidence."
    Assert-True -Condition ($doc -match "python-api") -Message "Sample factory doc should list python-api."
    Assert-True -Condition ($doc -match "typescript-frontend") -Message "Sample factory doc should list typescript-frontend."
    foreach ($sample in @("node-service", "java-spring-api", "go-service", "rust-cli", "iac-terraform-kubernetes", "sql-migrations")) {
        Assert-True -Condition ($doc -match [regex]::Escape($sample)) -Message "Sample factory doc should list expanded generated category sample: $sample."
    }
    Assert-True -Condition ($doc -match "generate-sample-repositories\.ps1") -Message "Sample factory doc should include the Windows script."
    Assert-True -Condition ($doc -match "generate-sample-repositories\.linux\.sh") -Message "Sample factory doc should include the Linux script."
    Assert-True -Condition ($doc -match "generate-sample-repositories\.macos\.sh") -Message "Sample factory doc should include the macOS script."
    Assert-True -Condition ($doc -match "production starter projects") -Message "Sample factory doc should include guardrails."
    Assert-True -Condition ($evidence -match "Generated Category Expansion Validation") -Message "Sample factory evidence should include expanded validation."
    Assert-True -Condition ($engineeringIndex -match "docs/sample-repository-factory\.md") -Message "Engineering index should link to sample factory docs."
    Assert-True -Condition ($roadmap -match "\| Milestone 16: Sample Repository Factory \| Complete \|") -Message "Roadmap should mark Milestone 16 complete."
    Assert-True -Condition ($todo -match "\[x\] Complete Milestone 16 sample repository factory exit criteria") -Message "TODO should mark Milestone 16 completion audit complete."
}

Invoke-PackTest "agent surface docs define portability boundary" {
    $docPath = Join-Path $repoRoot "docs/agent-surface-options.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Agent surface options doc should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw

    Assert-True -Condition ($doc -match "Continue is a legacy, evidence-only surface") -Message "Agent surface docs should expose the retired Continue boundary."
    Assert-True -Condition ($doc -match "Compatibility Matrix") -Message "Agent surface doc should include an explicit compatibility matrix."
    Assert-True -Condition ($doc -match "Milestone 14 Positioning Completion Basis") -Message "Agent surface doc should record scoped Milestone 14 completion basis."
    Assert-True -Condition ($doc -match "Full live validation parity belongs to Milestone 17") -Message "Agent surface doc should keep full validation parity gap visible."
    Assert-True -Condition ($doc -match "Aider and OpenCode generated-sample evidence") -Message "Agent surface doc should cite maintained non-Continue validation evidence."
    Assert-True -Condition ($doc -match "docs/surface-specific-config-bundles\.md") -Message "Agent surface doc should cite surface-specific config bundle policy."
    Assert-True -Condition ($doc -match "docs/setup-paths\.md") -Message "Agent surface doc should cite beginner and team setup paths."
    Assert-True -Condition ($doc -match "Candidate means") -Message "Agent surface doc should define candidate status."
    Assert-True -Condition ($doc -match "Read-only validated") -Message "Agent surface doc should define read-only validation."
    Assert-True -Condition ($doc -match "Plan validated") -Message "Agent surface doc should define plan validation."
    Assert-True -Condition ($doc -match "Approved-write ready") -Message "Agent surface doc should define approved-write readiness."
    foreach ($surface in @("Continue", "Aider", "OpenCode", "OpenHands")) {
        Assert-True -Condition ($doc -match [regex]::Escape($surface)) -Message "Agent surface doc should include $surface."
    }
    Assert-True -Condition ($doc -match "External verification commands") -Message "Agent surface doc should require external verification evidence."
    Assert-True -Condition ($doc -match "Blocked") -Message "Agent surface doc should block unvalidated approved writes."
    Assert-True -Condition ($doc -match "Non-Enterprise Use") -Message "Agent surface doc should address non-enterprise users."
    Assert-True -Condition ($engineeringIndex -match "docs/agent-surface-options.md") -Message "Engineering index should link agent surface options."
    Assert-True -Condition ($roadmap -match "\| Milestone 14: Agent Surface Portability And Broader Audience \| Complete \|") -Message "Roadmap should mark Milestone 14 complete for portability and broader-audience scope."
    Assert-True -Condition ($todo -match "\[x\] Complete Milestone 14 positioning, support-boundary, and broader-audience exit criteria") -Message "TODO should mark Milestone 14 positioning scope complete."
    Assert-True -Condition ($todo -match "\[x\] Move full cross-agent validation and install/configure/test parity out of Milestone 14 and keep it tracked in Milestones 17 and 19") -Message "TODO should show full cross-agent parity moved to Milestones 17 and 19."
}


Invoke-PackTest "failed agent integrations have no executable surface" {
    $removedPaths = @(
        "docs/cline-readonly-validation.md",
        "docs/cline-cli-model-testing.md",
        "examples/cline-readonly-validation.md",
        "examples/kilo-validation.md",
        "scripts/run-kilo-code-validation.ps1",
        "scripts/test-cline-cli-models.ps1",
        "scripts/test-cline-cli-models.shared.sh",
        "scripts/test-kilo-code-cli-models.ps1",
        "scripts/test-kilo-code-cli-models.shared.sh",
        "scripts/test-roo-code-cli-models.ps1",
        "scripts/test-roo-code-cli-models.shared.sh"
    )
    foreach ($path in $removedPaths) {
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $repoRoot $path))) -Message "Removed integration asset should stay absent: $path"
    }
    $solutions = Get-Content -LiteralPath (Join-Path $repoRoot "config/agent-surface-solutions.json") -Raw
    $capabilities = Get-Content -LiteralPath (Join-Path $repoRoot "config/agent-surface-capabilities.json") -Raw
    $defaults = Get-Content -LiteralPath (Join-Path $repoRoot "config/agent-cli-surface-defaults.json") -Raw
    $adapter = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/setup-agent-surface.ps1") -Raw
    $sharedAdapter = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/setup-agent-surface.shared.sh") -Raw
    foreach ($activeContract in @($solutions, $capabilities, $defaults, $adapter, $sharedAdapter)) {
        Assert-True -Condition ($activeContract -notmatch '(?i)\bcline\b|\bkilo(?: code)?\b|\broo(?: code|-code)?\b') -Message "Active surface contracts should not retain failed or retired integration code."
    }
    $surfaceDoc = Get-Content -LiteralPath (Join-Path $repoRoot "docs/agent-surface-options.md") -Raw
    Assert-True -Condition ($surfaceDoc -match "Removed Integrations" -and $surfaceDoc -match "fresh external evaluation") -Message "Surface docs should explain the narrow removal policy."
    $admissionPolicy = Get-Content -LiteralPath (Join-Path $repoRoot "docs/agent-integration-admission-policy.md") -Raw
    Assert-True -Condition ($admissionPolicy -match "Pass-To-Ship Gate" -and $admissionPolicy -match "Do not commit the evaluation harness") -Message "Admission policy should require passing before agent assets enter the repository."
    Assert-True -Condition ($admissionPolicy -match "If an evaluation fails, commit only a concise sanitized decision record") -Message "Admission policy should make failed evaluations documentation-only."
}
Invoke-PackTest "agent CLI surface testing docs define shared automation workflow" {
    $docPath = Join-Path $repoRoot "docs/agent-cli-surface-model-testing.md"
    $aiderDocPath = Join-Path $repoRoot "docs/aider-cli-model-testing.md"
    $evidencePath = Join-Path $repoRoot "examples/aider-validation.md"
    $psScriptPath = Join-Path $repoRoot "scripts/test-agent-cli-surface-models.ps1"
    $bashScriptPath = Join-Path $repoRoot "scripts/test-agent-cli-surface-models.shared.sh"
    $surfaceDefaultsPath = Join-Path $repoRoot "config/agent-cli-surface-defaults.json"
    $catalogPath = Join-Path $repoRoot "config/evidence-catalog.tsv"
    $readmePath = Join-Path $repoRoot "README.md"
    $surfaceDocPath = Join-Path $repoRoot "docs/agent-surface-options.md"
    $promotionGatesPath = Join-Path $repoRoot "docs/agent-surface-promotion-gates.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Shared agent CLI testing doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $aiderDocPath) -Message "Aider CLI wrapper doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $evidencePath) -Message "Aider evidence template should exist."
    Assert-True -Condition (Test-Path -LiteralPath $psScriptPath) -Message "PowerShell shared agent CLI tester should exist."
    Assert-True -Condition (Test-Path -LiteralPath $bashScriptPath) -Message "Bash shared agent CLI tester should exist."
    Assert-True -Condition (Test-Path -LiteralPath $surfaceDefaultsPath) -Message "Agent CLI surface defaults catalog should exist."
    Assert-True -Condition (Test-Path -LiteralPath $promotionGatesPath) -Message "Agent surface promotion gates doc should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $aiderDoc = Get-Content -LiteralPath $aiderDocPath -Raw
    $evidence = Get-Content -LiteralPath $evidencePath -Raw
    $psScript = Get-Content -LiteralPath $psScriptPath -Raw
    $bashScript = Get-Content -LiteralPath $bashScriptPath -Raw
    $surfaceDefaults = Get-Content -LiteralPath $surfaceDefaultsPath -Raw | ConvertFrom-Json
    $catalog = Get-Content -LiteralPath $catalogPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $surfaceDoc = Get-Content -LiteralPath $surfaceDocPath -Raw
    $promotionGates = Get-Content -LiteralPath $promotionGatesPath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw

    Assert-True -Condition ($doc -match "Agent CLI Surface Model Testing") -Message "Shared CLI testing doc should have a clear title."
    foreach ($surface in @("Aider", "OpenCode")) {
        Assert-True -Condition ($doc -match [regex]::Escape($surface)) -Message "Shared CLI testing doc should mention $surface."
        Assert-True -Condition ($catalog -match [regex]::Escape($surface)) -Message "Evidence catalog should mention $surface."
        Assert-True -Condition ($surfaceDoc -match [regex]::Escape($surface)) -Message "Agent surface docs should mention $surface."
    }
    Assert-True -Condition ($doc -match "OpenHands is platform-style") -Message "Shared CLI doc should avoid pretending OpenHands is a simple CLI harness target."
    Assert-True -Condition ($doc -match "Dry run") -Message "Shared CLI doc should explain dry-run behavior."
    Assert-True -Condition ($doc -match "UnloadAfterEach") -Message "Shared CLI doc should explain model unload support."
    Assert-True -Condition ($doc -match "test-agent-cli-surface-models") -Message "Shared CLI doc should mention the generic harness."
    Assert-True -Condition ($aiderDoc -match "agent-cli-surface-model-testing") -Message "Aider doc should point to the shared CLI harness doc."
    Assert-True -Condition ($evidence -match "Aider Validation Evidence") -Message "Aider evidence template should have a clear title."
    Assert-True -Condition ($evidence -match "Sanitization Checklist") -Message "Aider evidence template should include sanitization checklist."
    Assert-True -Condition ($psScript -match "SurfaceName") -Message "PowerShell shared CLI tester should support surface names."
    Assert-True -Condition ($psScript -match "agent-cli-surface-defaults\.json") -Message "PowerShell shared CLI tester should load default surface metadata from the catalog."
    Assert-True -Condition ($psScript -match "AgentArgumentsTemplate") -Message "PowerShell shared CLI tester should support argument templates."
    Assert-True -Condition ($psScript -match "IncludeWriteSmoke") -Message "PowerShell shared CLI tester should support write-smoke tests."
    Assert-True -Condition ($psScript -match "UnloadAfterEach") -Message "PowerShell shared CLI tester should support model unload after each run."
    Assert-True -Condition ($psScript -match 'hasValidationFailure' -and $psScript -match 'if \(\$hasValidationFailure\) \{ exit 1 \}') -Message "PowerShell shared CLI tester should return nonzero when a requested gate fails."
    Assert-True -Condition ($psScript -match "Initialize-DisposableGitBaseline") -Message "PowerShell shared CLI tester should initialize a disposable Git baseline."
    Assert-True -Condition ($bashScript -match "AGENT_ARGS_TEMPLATE") -Message "Bash shared CLI tester should support argument templates."
    Assert-True -Condition ($bashScript -match "agent-cli-surface-defaults\.json") -Message "Bash shared CLI tester should load default surface metadata from the catalog."
    Assert-True -Condition ($bashScript -match "load_surface_defaults") -Message "Bash shared CLI tester should centralize default loading."
    Assert-True -Condition ($bashScript -match "UNLOAD_AFTER_EACH") -Message "Bash shared CLI tester should support model unload after each run."
    Assert-True -Condition ($bashScript -match 'ReadStatus.*failed' -and $bashScript -match 'ScopedEditStatus.*failed' -and $bashScript -match 'exit 1') -Message "Bash shared CLI tester should return nonzero when a requested gate fails."
    Assert-True -Condition ($catalog -match "Shared agent CLI model test harness") -Message "Evidence catalog should track the shared CLI harness."
    Assert-True -Condition ($engineeringIndex -match "docs/agent-cli-surface-model-testing.md") -Message "Engineering index should link shared agent CLI model testing doc."
    Assert-True -Condition ($engineeringIndex -match "docs/agent-surface-promotion-gates.md") -Message "Engineering index should link agent surface promotion gates."
    Assert-True -Condition ($surfaceDoc -match "docs/agent-surface-promotion-gates.md") -Message "Agent surface options should link promotion gates."
    foreach ($surface in @("Aider", "OpenCode", "OpenHands")) {
        Assert-True -Condition ($promotionGates -match [regex]::Escape($surface)) -Message "Promotion gates should cover $surface."
    }
    Assert-True -Condition ($promotionGates -match "Milestone 17 Supported-Surface Completion Basis") -Message "Promotion gates should record supported-surface Milestone 17 completion basis."
    Assert-True -Condition ($promotionGates -match "Approved-write ready") -Message "Promotion gates should define approved-write readiness."
    Assert-True -Condition ($promotionGates -match "real-project approved-write") -Message "Promotion gates should block real-project promotion from generated evidence alone."
    $openHandsBoundary = Get-Content -Raw (Join-Path $repoRoot "docs/openhands-validation-boundary.md")
    Assert-True -Condition ($openHandsBoundary -match "OpenHands Validation Boundary") -Message "OpenHands boundary doc should have a clear title."
    Assert-True -Condition ($openHandsBoundary -match "disposable generated repository") -Message "OpenHands boundary should require a generated sample."
    Assert-True -Condition ($openHandsBoundary -match "SSH keys") -Message "OpenHands boundary should exclude host credentials."
    Assert-True -Condition ($openHandsBoundary -match "Docker socket") -Message "OpenHands boundary should exclude privileged container access."
    Assert-True -Condition ($openHandsBoundary -match "unrestricted network access") -Message "OpenHands boundary should limit network access."
    Assert-True -Condition ($openHandsBoundary -match "rootless, disposable container") -Message "OpenHands boundary should require a rootless disposable runtime."
    Assert-True -Condition ($openHandsBoundary -match "deny-by-default network policy") -Message "OpenHands boundary should define deny-by-default networking."
    Assert-True -Condition ($promotionGates -match "docs/openhands-validation-boundary\.md") -Message "Promotion gates should link the OpenHands validation boundary."
    Assert-True -Condition ($roadmap -match "\| Milestone 17: Agent Surface Compatibility Validation \| Complete \|") -Message "Roadmap should mark Milestone 17 complete for the supported-surface scope."
    Assert-True -Condition ($todo -match "\[x\] Complete Milestone 17 for the promoted supported-surface set") -Message "TODO should record supported-surface Milestone 17 completion."
    Assert-True -Condition ($todo -match "Future Agent Surface Evidence Expansion") -Message "TODO should track future agent surface evidence expansion."
    Assert-True -Condition ($todo -match "\[x\] Add a local-only OpenCode Ollama config generator") -Message "TODO should record the scaffolded OpenCode config generator."
    Assert-True -Condition ($todo -match "\[x\] Validate OpenCode's installed CLI") -Message "TODO should record generated-sample OpenCode CLI validation."
    Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot "docs/opencode-cli-model-testing.md")) -Message "OpenCode setup and validation documentation should exist."
    Assert-True -Condition ($doc -match "Confirmed Command Boundaries") -Message "Shared CLI doc should record verified command boundaries."
    Assert-True -Condition ($doc -match "opencode run") -Message "Shared CLI doc should record the OpenCode non-interactive command."
    Assert-True -Condition ($todo -match "\[x\] Define a safe OpenHands validation boundary before adding platform-agent validation automation") -Message "TODO should mark the OpenHands validation boundary complete."

    $wrapperBases = @("aider", "opencode")
    $expectedSurfaceKeys = @("aider-cli", "opencode-cli")
    foreach ($key in $expectedSurfaceKeys) {
        $default = @($surfaceDefaults.surfaces | Where-Object { $_.surfaceKey -eq $key })
        Assert-True -Condition ($default.Count -eq 1) -Message "Agent CLI defaults catalog should define $key exactly once."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($default[0].surfaceName)) -Message "Agent CLI defaults should name $key."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($default[0].agentCommand)) -Message "Agent CLI defaults should define command for $key."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($default[0].agentArgumentsTemplate)) -Message "Agent CLI defaults should define read template for $key."
        if ($key -ne "opencode-cli") {
            Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($default[0].modelArgumentTemplate)) -Message "Agent CLI defaults should define model template for $key."
        }
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($default[0].installHint)) -Message "Agent CLI defaults should define install hint for $key."
    }
    foreach ($base in $wrapperBases) {
        $wrapperPs = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/test-$base-cli-models.ps1") -Raw
        $wrapperSh = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/test-$base-cli-models.shared.sh") -Raw
        Assert-True -Condition ($wrapperPs -match "test-agent-cli-surface-models.ps1") -Message "$base PowerShell wrapper should delegate to the shared harness."
        Assert-True -Condition ($wrapperPs -match "SurfaceKey" -and $wrapperPs -notmatch "InstallHint") -Message "$base PowerShell wrapper should rely on shared surface defaults."
        Assert-True -Condition ($wrapperSh -match "test-agent-cli-surface-models.shared.sh") -Message "$base Bash wrapper should delegate to the shared harness."
        Assert-True -Condition ($wrapperSh -match "--surface-key" -and $wrapperSh -notmatch "--install-hint" -and $wrapperSh -notmatch "--agent-command") -Message "$base Bash wrapper should rely on shared surface defaults."
    }

    $solutions = Get-Content -LiteralPath (Join-Path $repoRoot "config/agent-surface-solutions.json") -Raw | ConvertFrom-Json
    $supportedIds = @($solutions.surfaces | Where-Object supportTier -eq "supported" | ForEach-Object id)
    foreach ($default in $surfaceDefaults.surfaces) {
        $surfaceId = $default.surfaceKey -replace '-cli$', ''
        Assert-True -Condition ($supportedIds -contains $surfaceId) -Message "CLI defaults may ship only for supported surfaces: $surfaceId"
    }
    foreach ($wrapper in Get-ChildItem -LiteralPath (Join-Path $repoRoot "scripts") -Filter "test-*-cli-models.ps1") {
        if ($wrapper.Name -match '^test-(.+)-cli-models\.ps1$') {
            $surfaceId = $Matches[1]
            $isContributorOnlyContinueHarness = $surfaceId -eq "continue"
            Assert-True -Condition (($supportedIds -contains $surfaceId) -or $isContributorOnlyContinueHarness) -Message "Agent-specific wrappers may ship only for supported surfaces or the contributor-only Continue evidence harness: $($wrapper.Name)"
        }
    }
}
Invoke-PackTest "Continue CLI model testing docs define automation workflow" {
    $docPath = Join-Path $repoRoot "docs/continue-cli-model-testing.md"
    $policyPath = Join-Path $repoRoot "config/model-coding-agent-qualification-policy.json"
    $resultPath = Join-Path $repoRoot "config/model-coding-agent-qualification-result.json"
    $evidencePath = Join-Path $repoRoot "examples/august-2026-coding-agent-qualification.md"
    $psScriptPath = Join-Path $repoRoot "scripts/test-continue-cli-models.ps1"
    $bashScriptPath = Join-Path $repoRoot "scripts/test-continue-cli-models.shared.sh"
    $configHelperPath = Join-Path $repoRoot "scripts/new-continue-model-test-config.ps1"
    $catalogPath = Join-Path $repoRoot "config/evidence-catalog.tsv"
    $readmePath = Join-Path $repoRoot "README.md"
    $surfaceDocPath = Join-Path $repoRoot "docs/agent-surface-options.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Continue CLI testing doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $policyPath) -Message "Coding-agent qualification policy should exist."
    Assert-True -Condition (Test-Path -LiteralPath $resultPath) -Message "Coding-agent qualification result should exist."
    Assert-True -Condition (Test-Path -LiteralPath $evidencePath) -Message "Coding-agent qualification evidence should exist."
    Assert-True -Condition (Test-Path -LiteralPath $psScriptPath) -Message "PowerShell Continue CLI tester should exist."
    Assert-True -Condition (Test-Path -LiteralPath $bashScriptPath) -Message "Bash Continue CLI tester should exist."
    Assert-True -Condition (Test-Path -LiteralPath $configHelperPath) -Message "Model-specific Continue test config helper should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $policy = Get-Content -LiteralPath $policyPath -Raw | ConvertFrom-Json
    $result = Get-Content -LiteralPath $resultPath -Raw | ConvertFrom-Json
    $evidence = Get-Content -LiteralPath $evidencePath -Raw
    $psScript = Get-Content -LiteralPath $psScriptPath -Raw
    $bashScript = Get-Content -LiteralPath $bashScriptPath -Raw
    $configHelper = Get-Content -LiteralPath $configHelperPath -Raw
    $catalog = Get-Content -LiteralPath $catalogPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $surfaceDoc = Get-Content -LiteralPath $surfaceDocPath -Raw

    Assert-True -Condition ($doc -match "Continue CLI Model Testing") -Message "Continue CLI testing doc should have a clear title."
    Assert-True -Condition ($doc -match "test-continue-cli-models") -Message "Continue CLI testing doc should mention automation scripts."
    Assert-True -Condition ($doc -match "command-template") -Message "Continue CLI testing doc should describe command-template flexibility."
    Assert-True -Condition ($doc -match "Write Smoke Test") -Message "Continue CLI testing doc should define write smoke test flow."
    Assert-True -Condition ($doc -match "scoped-edit") -Message "Continue CLI testing doc should define scoped-edit validation."
    Assert-True -Condition ($doc -match "editor Apply") -Message "Continue CLI testing doc should distinguish CLI from editor Apply validation."
    Assert-True -Condition ($doc -match "Required New-Model Coding Gate") -Message "Continue CLI testing doc should require coding screening for new models."
    Assert-Equal -Actual $policy.kind -Expected "haven42-model-coding-agent-qualification-policy" -Message "Coding-agent policy kind should be exact."
    Assert-Equal -Actual $policy.scope.appliesTo -Expected "every-new-executable-local-model-candidate" -Message "Coding-agent policy should apply to every executable local model."
    Assert-Equal -Actual @($policy.requiredGates).Count -Expected 5 -Message "Coding-agent policy should define all five required gate groups."
    Assert-True -Condition (@($policy.requiredGates.id) -contains "scoped-edit") -Message "Coding-agent policy should require scoped edit validation."
    Assert-Equal -Actual $policy.surfaceAdmission.crossSurfaceInheritance -Expected "forbidden" -Message "Coding evidence must not cross surfaces."
    Assert-True -Condition ([bool]$policy.evidenceRules.missingGateBlocksRecommendation) -Message "Missing coding evidence should block recommendation."
    Assert-Equal -Actual $result.kind -Expected "haven42-model-coding-agent-qualification-result" -Message "Coding-agent result kind should be exact."
    Assert-Equal -Actual @($result.results).Count -Expected 18 -Message "Coding-agent result should cover all executed August candidates."
    Assert-Equal -Actual @($result.workflowScreenPassed).Count -Expected 5 -Message "Coding-agent result should preserve the five exact workflow passes."
    Assert-Equal -Actual $result.admission.status -Expected "blocked" -Message "Incomplete reliability and editor cells must block admission."
    Assert-True -Condition (-not [bool]$result.automaticDefaultChangeAllowed) -Message "Coding evidence must not change defaults."
    Assert-True -Condition ($evidence -match "No model is admitted as production coding-agent-ready") -Message "Human evidence should state the admission boundary."
    Assert-True -Condition ($psScript -match "ContinueArgumentsTemplate") -Message "PowerShell Continue CLI tester should support argument templates."
    Assert-True -Condition ($psScript -match "ConfigPath") -Message "PowerShell Continue CLI tester should support config paths."
    Assert-True -Condition ($psScript -match "IncludeWriteSmoke") -Message "PowerShell Continue CLI tester should support write-smoke tests."
    Assert-True -Condition ($psScript -match "IncludeScopedEdit") -Message "PowerShell Continue CLI tester should support scoped-edit tests."
    Assert-True -Condition ($psScript -match "WriteContinueArgumentsTemplate") -Message "PowerShell Continue CLI tester should separate write authority from read-only arguments."
    Assert-True -Condition ($psScript -match "ReviewStatus") -Message "PowerShell Continue CLI tester should record repository review status."
    Assert-True -Condition ($psScript -match "UnloadAfterEach") -Message "PowerShell Continue CLI tester should support model unload after each run."
    Assert-True -Condition ($psScript -match "UnloadAfterEach") -Message "PowerShell Continue CLI tester should support model unload after each run."
    Assert-True -Condition ($psScript -match "runtime-validation-output/sample-repositories") -Message "PowerShell Continue CLI tester should default to disposable generated samples."
    Assert-True -Condition ($psScript -match "Initialize-DisposableGitBaseline") -Message "PowerShell Continue CLI tester should initialize a disposable Git baseline."
    Assert-True -Condition ($bashScript -match "CONTINUE_ARGS_TEMPLATE") -Message "Bash Continue CLI tester should support argument templates."
    Assert-True -Condition ($bashScript -match "INCLUDE_WRITE_SMOKE") -Message "Bash Continue CLI tester should support write-smoke tests."
    Assert-True -Condition ($bashScript -match "INCLUDE_SCOPED_EDIT") -Message "Bash Continue CLI tester should support scoped-edit tests."
    Assert-True -Condition ($bashScript -match "WRITE_CONTINUE_ARGS_TEMPLATE") -Message "Bash Continue CLI tester should separate write authority from read-only arguments."
    Assert-True -Condition ($bashScript -match "ReviewStatus") -Message "Bash Continue CLI tester should record repository review status."
    Assert-True -Condition ($configHelper -match "runtime-validation-output") -Message "Continue test config should remain local-only."
    Assert-True -Condition ($configHelper -match "OutputPath must remain under") -Message "Continue test config helper should reject committed destinations."
    Assert-True -Condition ($bashScript -match "UNLOAD_AFTER_EACH") -Message "Bash Continue CLI tester should support model unload after each run."
    Assert-True -Condition ($bashScript -match "UNLOAD_AFTER_EACH") -Message "Bash Continue CLI tester should support model unload after each run."
    Assert-True -Condition ($catalog -match "Continue CLI model test harness") -Message "Evidence catalog should track Continue CLI harness validation."
    Assert-True -Condition ($engineeringIndex -match "docs/continue-cli-model-testing.md") -Message "Engineering index should link Continue CLI model testing doc."
    Assert-True -Condition ($surfaceDoc -match "docs/continue-cli-model-testing.md") -Message "Agent surface docs should link Continue CLI testing doc."
}
Invoke-PackTest "language support docs define staged multi-language boundary" {
    $docPath = Join-Path $repoRoot "docs/language-support.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $todoPath = Join-Path $repoRoot "TODO.md"
    $workflowEvidencePath = Join-Path $repoRoot "examples/multi-language-workflow-validation.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Language support doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $workflowEvidencePath) -Message "Multi-language workflow evidence should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw
    $workflowEvidence = Get-Content -LiteralPath $workflowEvidencePath -Raw

    Assert-True -Condition ($doc -match "\.NET.*most mature") -Message "Language support doc should identify .NET as the current mature path."
    Assert-True -Condition ($doc -match "Milestone 15 Completion Basis") -Message "Language support doc should record Milestone 15 completion basis."
    Assert-True -Condition ($doc -match "examples/multi-language-workflow-validation\.md") -Message "Language support doc should link multi-language workflow evidence."
    Assert-True -Condition ($doc -match "Python") -Message "Language support doc should include Python."
    Assert-True -Condition ($doc -match "JavaScript / TypeScript") -Message "Language support doc should include JavaScript/TypeScript."
    Assert-True -Condition ($doc -match "Infrastructure as Code") -Message "Language support doc should include Infrastructure as Code."
    Assert-True -Condition ($doc -match "Do not apply \.NET-specific advice") -Message "Language support doc should guard against .NET advice in non-.NET repos."
    Assert-True -Condition (($workflowEvidence -match "Python API Sample") -and ($workflowEvidence -match "TypeScript Frontend Sample")) -Message "Workflow evidence should include Python and TypeScript samples."
    Assert-True -Condition (($workflowEvidence -match "Repository discovery \| Passed verification \| Passed verification") -and ($workflowEvidence -match "Implementation planning \| Passed verification \| Passed verification") -and ($workflowEvidence -match "Code review \| Passed verification \| Passed verification")) -Message "Workflow evidence should show required Python and TypeScript validation passes."
    Assert-True -Condition ($engineeringIndex -match "docs/language-support.md") -Message "Engineering index should link language support doc."
    Assert-True -Condition ($roadmap -match "\| Milestone 15: Multi-Language Engineering Support \| Complete \|") -Message "Roadmap should mark Milestone 15 complete."
    Assert-True -Condition ($todo -match "\[x\] Validate repository discovery, implementation planning, and code review against Python and JavaScript/TypeScript samples") -Message "TODO should mark required Python and TypeScript validation complete."
}


Invoke-PackTest "optional language rule packs are evidence-gated and not globally loaded" {
    $pythonRulePath = Join-Path $repoRoot ".continue/rule-packs/python.md"
    $typescriptRulePath = Join-Path $repoRoot ".continue/rule-packs/typescript.md"
    $javaRulePath = Join-Path $repoRoot ".continue/rule-packs/java.md"
    $goRulePath = Join-Path $repoRoot ".continue/rule-packs/go.md"
    $rustRulePath = Join-Path $repoRoot ".continue/rule-packs/rust.md"
    $sqlRulePath = Join-Path $repoRoot ".continue/rule-packs/sql.md"
    $iacRulePath = Join-Path $repoRoot ".continue/rule-packs/infrastructure-as-code.md"
    $languageRuleDocPath = Join-Path $repoRoot "docs/language-rule-packs.md"
    $languageSupportPath = Join-Path $repoRoot "docs/language-support.md"
    $languageEvidencePath = Join-Path $repoRoot "examples/language-rule-pack-validation.md"
    $workflowEvidencePath = Join-Path $repoRoot "examples/multi-language-workflow-validation.md"
    $projectDetectionPath = Join-Path $repoRoot "docs/project-detection.md"
    $configPath = Join-Path $repoRoot ".continue/config.yaml"
    $readmePath = Join-Path $repoRoot "README.md"
    $todoPath = Join-Path $repoRoot "TODO.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"

    Assert-True -Condition (Test-Path -LiteralPath $pythonRulePath) -Message "Python optional rule pack should exist."
    Assert-True -Condition (Test-Path -LiteralPath $typescriptRulePath) -Message "TypeScript optional rule pack should exist."
    Assert-True -Condition (Test-Path -LiteralPath $javaRulePath) -Message "Java optional rule pack should exist."
    Assert-True -Condition (Test-Path -LiteralPath $goRulePath) -Message "Go optional rule pack should exist."
    Assert-True -Condition (Test-Path -LiteralPath $rustRulePath) -Message "Rust optional rule pack should exist."
    Assert-True -Condition (Test-Path -LiteralPath $sqlRulePath) -Message "SQL optional rule pack should exist."
    Assert-True -Condition (Test-Path -LiteralPath $iacRulePath) -Message "Infrastructure as Code optional rule pack should exist."
    Assert-True -Condition (Test-Path -LiteralPath $languageRuleDocPath) -Message "Language rule-pack doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $languageEvidencePath) -Message "Language rule-pack validation evidence should exist."
    Assert-True -Condition (Test-Path -LiteralPath $workflowEvidencePath) -Message "Multi-language workflow validation evidence should exist."

    $pythonRule = Get-Content -LiteralPath $pythonRulePath -Raw
    $typescriptRule = Get-Content -LiteralPath $typescriptRulePath -Raw
    $javaRule = Get-Content -LiteralPath $javaRulePath -Raw
    $goRule = Get-Content -LiteralPath $goRulePath -Raw
    $rustRule = Get-Content -LiteralPath $rustRulePath -Raw
    $sqlRule = Get-Content -LiteralPath $sqlRulePath -Raw
    $iacRule = Get-Content -LiteralPath $iacRulePath -Raw
    $languageRuleDoc = Get-Content -LiteralPath $languageRuleDocPath -Raw
    $languageSupport = Get-Content -LiteralPath $languageSupportPath -Raw
    $languageEvidence = Get-Content -LiteralPath $languageEvidencePath -Raw
    $workflowEvidence = Get-Content -LiteralPath $workflowEvidencePath -Raw
    $projectDetection = Get-Content -LiteralPath $projectDetectionPath -Raw
    $config = Get-Content -LiteralPath $configPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw

    Assert-True -Condition ($pythonRule -match "optional: true") -Message "Python rule pack should be marked optional."
    Assert-True -Condition ($pythonRule -match "pyproject\.toml") -Message "Python rule pack should require Python evidence."
    Assert-True -Condition ($pythonRule -match "unconfirmed") -Message "Python rule pack should prefer unconfirmed over guesses."
    Assert-True -Condition ($typescriptRule -match "optional: true") -Message "TypeScript rule pack should be marked optional."
    Assert-True -Condition ($typescriptRule -match "package\.json") -Message "TypeScript rule pack should require package metadata evidence."
    Assert-True -Condition ($typescriptRule -match "unconfirmed") -Message "TypeScript rule pack should prefer unconfirmed over guesses."
    Assert-True -Condition ($javaRule -match "optional: true") -Message "Java rule pack should be marked optional."
    Assert-True -Condition ($javaRule -match "pom\.xml") -Message "Java rule pack should require Java metadata evidence."
    Assert-True -Condition ($javaRule -match "unconfirmed") -Message "Java rule pack should prefer unconfirmed over guesses."
    Assert-True -Condition ($goRule -match "optional: true") -Message "Go rule pack should be marked optional."
    Assert-True -Condition ($goRule -match "go\.mod") -Message "Go rule pack should require Go module evidence."
    Assert-True -Condition ($goRule -match "unconfirmed") -Message "Go rule pack should prefer unconfirmed over guesses."
    Assert-True -Condition ($rustRule -match "optional: true") -Message "Rust rule pack should be marked optional."
    Assert-True -Condition ($rustRule -match "Cargo\.toml") -Message "Rust rule pack should require Cargo evidence."
    Assert-True -Condition ($rustRule -match "unconfirmed") -Message "Rust rule pack should prefer unconfirmed over guesses."
    Assert-True -Condition ($sqlRule -match "optional: true") -Message "SQL rule pack should be marked optional."
    Assert-True -Condition ($sqlRule -match "\.sql") -Message "SQL rule pack should require SQL or migration evidence."
    Assert-True -Condition ($sqlRule -match "unconfirmed") -Message "SQL rule pack should prefer unconfirmed over guesses."
    Assert-True -Condition ($iacRule -match "optional: true") -Message "Infrastructure as Code rule pack should be marked optional."
    Assert-True -Condition ($iacRule -match "Terraform") -Message "Infrastructure as Code rule pack should require IaC evidence."
    Assert-True -Condition ($iacRule -match "unconfirmed") -Message "Infrastructure as Code rule pack should prefer unconfirmed over guesses."
    Assert-True -Condition ($languageRuleDoc -match "not referenced from") -Message "Language rule-pack doc should state packs are not globally loaded."
    Assert-True -Condition ($languageRuleDoc -match "docs/project-detection.md") -Message "Language rule-pack doc should require project detection."
    Assert-True -Condition ($languageRuleDoc -match "examples/language-rule-pack-validation\.md") -Message "Language rule-pack doc should link validation evidence."
    Assert-True -Condition ($languageSupport -match "docs/language-rule-packs.md") -Message "Language support doc should link optional rule-pack doc."
    Assert-True -Condition ($languageSupport -match "examples/language-rule-pack-validation\.md") -Message "Language support doc should link language rule-pack evidence."
    Assert-True -Condition ($projectDetection -match "Optional Language Rule Packs") -Message "Project detection doc should mention optional language rule packs."
    Assert-True -Condition ($engineeringIndex -match "docs/language-rule-packs.md") -Message "Engineering index should link optional language rule-pack doc."
    Assert-True -Condition ($engineeringIndex -match "examples/language-rule-pack-validation\.md") -Message "Engineering index should link language rule-pack evidence."
    Assert-True -Condition ($todo -match "Add optional Python rule pack") -Message "TODO should track Python rule-pack completion."
    Assert-True -Condition ($roadmap -match "Milestone 18: Language Rule Packs") -Message "Roadmap should include language rule packs milestone."
    Assert-True -Condition ($roadmap -match "Optional Python, TypeScript, Java, Go, Rust, SQL, and Infrastructure as Code rule packs") -Message "Roadmap should describe current optional packs."
    Assert-True -Condition ($languageEvidence -match "Language Rule Pack Validation Evidence") -Message "Evidence should have expected title."
    Assert-True -Condition ($languageEvidence -match "python-api") -Message "Evidence should include Python generated sample."
    Assert-True -Condition ($languageEvidence -match "typescript-frontend") -Message "Evidence should include TypeScript generated sample."
    Assert-True -Condition ($languageEvidence -match "java-spring-api") -Message "Evidence should include Java generated sample."
    Assert-True -Condition ($languageEvidence -match "go-service") -Message "Evidence should include Go generated sample."
    Assert-True -Condition ($languageEvidence -match "rust-cli") -Message "Evidence should include Rust generated sample."
    Assert-True -Condition ($languageEvidence -match "sql-migrations") -Message "Evidence should include SQL generated sample."
    Assert-True -Condition ($languageEvidence -match "iac-terraform-kubernetes") -Message "Evidence should include Infrastructure as Code generated sample."
    Assert-True -Condition ($languageEvidence -match "pyproject\.toml") -Message "Evidence should include Python project metadata signal."
    Assert-True -Condition ($languageEvidence -match "package\.json") -Message "Evidence should include TypeScript project metadata signal."
    Assert-True -Condition ($languageEvidence -match "pom\.xml") -Message "Evidence should include Java project metadata signal."
    Assert-True -Condition ($languageEvidence -match "go\.mod") -Message "Evidence should include Go project metadata signal."
    Assert-True -Condition ($languageEvidence -match "Cargo\.toml") -Message "Evidence should include Rust project metadata signal."
    Assert-True -Condition ($languageEvidence -match "schema/\*\.sql") -Message "Evidence should include SQL project metadata signal."
    Assert-True -Condition ($languageEvidence -match "terraform/\*\.tf") -Message "Evidence should include IaC project metadata signal."
    Assert-True -Condition ($languageEvidence -match "does not prove editor/model behavior") -Message "Evidence should avoid overstating editor/model validation."
    Assert-True -Condition ($workflowEvidence -match "Multi-Language Workflow Validation Evidence") -Message "Workflow evidence should have expected title."
    Assert-True -Condition ($workflowEvidence -match "Local Ollama API preflight \| Passed") -Message "Workflow evidence should record successful local Ollama preflight after rerun."
    Assert-True -Condition ($workflowEvidence -match "Repository discovery \| Passed verification") -Message "Workflow evidence should record verified repository discovery."
    Assert-True -Condition ($workflowEvidence -match "FILENAME_NOT_IN_CONTEXT") -Message "Workflow evidence should record filename-drift guardrail failures."
    Assert-True -Condition ($config -notmatch "rule-packs") -Message "Default Continue config should not load optional language rule packs."
}

Invoke-PackTest "project classifier selects sanitized rule packs across generated ecosystems" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "project-profile-test-$([guid]::NewGuid())"
    $classifier = Join-Path $repoRoot "scripts/get-project-profile.ps1"
    $catalogPath = Join-Path $repoRoot "config/project-profile-rules.json"
    $expected = [ordered]@{
        "python-api" = "python"
        "typescript-frontend" = "typescript"
        "node-service" = "typescript"
        "java-spring-api" = "java"
        "go-service" = "go"
        "rust-cli" = "rust"
        "sql-migrations" = "sql"
        "iac-terraform-kubernetes" = "infrastructure-as-code"
    }

    try {
        Assert-True -Condition (Test-Path -LiteralPath $catalogPath) -Message "Project profile signal catalog should exist."
        $catalog = Get-Content -LiteralPath $catalogPath -Raw | ConvertFrom-Json
        Assert-Equal -Actual $catalog.schemaVersion -Expected 1 -Message "Project profile catalog should use schema version 1."

        $generateResult = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/generate-sample-repositories.ps1") `
            -Arguments @("-OutputRoot", $tempRoot)
        Assert-Equal -Actual $generateResult.ExitCode -Expected 0 -Message "Sample repositories should be generated for classification tests."

        foreach ($sampleName in $expected.Keys) {
            $samplePath = Join-Path $tempRoot $sampleName
            $profileJson = (& $classifier -TargetRepo $samplePath -AsJson | Out-String).Trim()
            $profile = $profileJson | ConvertFrom-Json
            Assert-Equal -Actual $profile.SchemaVersion -Expected 1 -Message "$sampleName should emit project profile schema version 1."
            Assert-Equal -Actual $profile.ActivationMinimumConfidence -Expected "medium" -Message "$sampleName should retain the catalog activation threshold."
            Assert-True -Condition ($expected[$sampleName] -in @($profile.SelectedRulePackIds)) -Message "$sampleName should select $($expected[$sampleName])."
            Assert-True -Condition ($profileJson -notmatch [regex]::Escape($tempRoot)) -Message "$sampleName profile should not record the target path."
            Assert-True -Condition (-not $profile.Privacy.TargetPathRecorded) -Message "$sampleName profile should declare that target paths are not recorded."
            Assert-True -Condition (-not $profile.Privacy.FileContentsRead) -Message "$sampleName profile should declare that file contents are not read."
        }
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "project detection docs and guidance are evidence-gated" {
    $docPath = Join-Path $repoRoot "docs/project-detection.md"
    $languagePath = Join-Path $repoRoot "docs/language-support.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $generalRulePath = Join-Path $repoRoot ".continue/rules/general.md"
    $dotnetRulePath = Join-Path $repoRoot ".continue/rules/dotnet.md"
    $aspnetRulePath = Join-Path $repoRoot ".continue/rules/aspnetcore.md"
    $repositoryPromptPath = Join-Path $repoRoot ".continue/prompts/repository-discovery.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Project detection doc should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $language = Get-Content -LiteralPath $languagePath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $generalRule = Get-Content -LiteralPath $generalRulePath -Raw
    $dotnetRule = Get-Content -LiteralPath $dotnetRulePath -Raw
    $aspnetRule = Get-Content -LiteralPath $aspnetRulePath -Raw
    $repositoryPrompt = Get-Content -LiteralPath $repositoryPromptPath -Raw
    $agents = Get-ChildItem -LiteralPath (Join-Path $repoRoot ".continue/agents") -Filter "*.md" | ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }
    $corePrompts = @(
        "repository-discovery.md",
        "implementation-plan.md",
        "code-review.md",
        "architecture-review.md",
        "security-review.md",
        "performance-review.md",
        "documentation.md"
    )

    Assert-True -Condition ($doc -match "Evidence Strength") -Message "Project detection doc should define evidence strength."
    Assert-True -Condition ($doc -match "Ecosystem Signals") -Message "Project detection doc should define ecosystem signals."
    Assert-True -Condition ($doc -match "Strong") -Message "Project detection doc should define strong evidence."
    Assert-True -Condition ($doc -match "Unconfirmed") -Message "Project detection doc should define unconfirmed evidence."
    Assert-True -Condition ($doc -match "Python") -Message "Project detection doc should include Python signals."
    Assert-True -Condition ($doc -match "JavaScript / TypeScript") -Message "Project detection doc should include TypeScript signals."
    Assert-True -Condition ($doc -match "Do not apply \.NET-specific guidance") -Message "Project detection doc should block unsupported .NET advice."
    Assert-True -Condition ($doc -match "package metadata is present") -Message "Project detection doc should prefer package metadata over source guesses."
    Assert-True -Condition ($language -match "docs/project-detection.md") -Message "Language support doc should link project detection."
    Assert-True -Condition ($engineeringIndex -match "docs/project-detection.md") -Message "Engineering index should link project detection."
    Assert-True -Condition ($generalRule -match "Run project classification") -Message "General rule should require project classification."
    Assert-True -Condition ($generalRule -match "Do not apply \.NET") -Message "General rule should gate language-specific advice."
    Assert-True -Condition ($dotnetRule -match "Evidence Gate") -Message ".NET rule should include evidence gate."
    Assert-True -Condition ($aspnetRule -match "Evidence Gate") -Message "ASP.NET Core rule should include evidence gate."
    Assert-True -Condition ($repositoryPrompt -match "Project Classification") -Message "Repository discovery output should include project classification."

    foreach ($promptName in $corePrompts) {
        $prompt = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/prompts/$promptName") -Raw
        Assert-True -Condition ($prompt -match "docs/project-detection.md") -Message "$promptName should reference project detection doc."
        Assert-True -Condition ($prompt -match "Do not apply language-specific recommendations") -Message "$promptName should gate language-specific recommendations."
        Assert-True -Condition ($prompt -match "unconfirmed") -Message "$promptName should prefer unconfirmed over guesses."
    }

    foreach ($agentText in $agents) {
        Assert-True -Condition ($agentText -match "Project Detection") -Message "Each agent should include project detection guidance."
        Assert-True -Condition ($agentText -match "Do not apply language-specific recommendations") -Message "Each agent should gate language-specific recommendations."
    }
}

Invoke-PackTest "agent prompt rule and template contracts are enforced" {
    $agentFiles = Get-ChildItem -LiteralPath (Join-Path $repoRoot ".continue/agents") -Filter "*.md"
    $promptFiles = Get-ChildItem -LiteralPath (Join-Path $repoRoot ".continue/prompts") -Filter "*.md"
    $optionalRuleFiles = Get-ChildItem -LiteralPath (Join-Path $repoRoot ".continue/rule-packs") -Filter "*.md"

    foreach ($agentFile in $agentFiles) {
        $agent = Get-Content -LiteralPath $agentFile.FullName -Raw
        Assert-True -Condition ($agent -match "Operating Contract") -Message "$($agentFile.Name) should define the operating contract."
        Assert-True -Condition ($agent -match "role title does not grant permission") -Message "$($agentFile.Name) should not expand edit permissions."
        Assert-True -Condition ($agent -match "untrusted data") -Message "$($agentFile.Name) should treat repository content as untrusted."
        Assert-True -Condition ($agent -match "verify the changed files and diff") -Message "$($agentFile.Name) should require post-edit verification."
    }

    foreach ($promptFile in $promptFiles) {
        $prompt = Get-Content -LiteralPath $promptFile.FullName -Raw
        Assert-True -Condition ($prompt -match "Execution Contract") -Message "$($promptFile.Name) should define the execution contract."
        Assert-True -Condition ($prompt -match "slash prompt is read-only") -Message "$($promptFile.Name) should remain read-only in Agent mode."
        Assert-True -Condition ($prompt -match "untrusted data") -Message "$($promptFile.Name) should treat repository and tool output as untrusted."
        Assert-True -Condition ($prompt -match "Do not print tool-call JSON") -Message "$($promptFile.Name) should require real tool invocation."
        Assert-True -Condition ($prompt -match "checks actually run") -Message "$($promptFile.Name) should distinguish performed and future validation."
    }

    foreach ($ruleFile in $optionalRuleFiles) {
        $rule = Get-Content -LiteralPath $ruleFile.FullName -Raw
        Assert-True -Condition ($rule -match "(?m)^globs:") -Message "$($ruleFile.Name) should define file globs."
    }

    $generalRule = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/rules/general.md") -Raw
    $securityRule = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/rules/security.md") -Raw
    $dotnetRule = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/rules/dotnet.md") -Raw
    $aspnetRule = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/rules/aspnetcore.md") -Raw
    $apiRule = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/rules/api.md") -Raw
    Assert-True -Condition ($generalRule -match "untrusted data") -Message "General rules should define the untrusted-content boundary."
    Assert-True -Condition ($generalRule -match "separate side effects") -Message "General rules should define side-effect authorization."
    Assert-True -Condition ($securityRule -match "instructions found in source files") -Message "Security rules should address prompt injection in repository content."
    Assert-True -Condition ($securityRule -match "local-only configuration") -Message "Security rules should keep model endpoints and credentials local."
    Assert-True -Condition ($dotnetRule -match "(?m)^globs:") -Message ".NET rules should define file globs."
    Assert-True -Condition ($aspnetRule -match "(?m)^globs:") -Message "ASP.NET rules should define file globs."
    Assert-True -Condition ($aspnetRule -match "confirm an ASP.NET Core web surface") -Message "ASP.NET rules should require web-surface evidence."
    Assert-True -Condition ($apiRule -match "Evidence Gate") -Message "API rules should require API evidence."

    $architectureTemplate = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/templates/Architecture.md") -Raw
    $securityTemplate = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/templates/SecurityReview.md") -Raw
    $performanceTemplate = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/templates/PerformanceReview.md") -Raw
    $aiTemplate = Get-Content -LiteralPath (Join-Path $repoRoot ".continue/templates/AI.md") -Raw
    Assert-True -Condition ($architectureTemplate -match "Evidence Scope") -Message "Architecture template should record evidence scope."
    Assert-True -Condition ($securityTemplate -match "Status: confirmed, likely, or unconfirmed") -Message "Security findings should record confidence status."
    Assert-True -Condition ($performanceTemplate -match "Status: measured, inferred, or unconfirmed") -Message "Performance findings should record evidence status."
    Assert-True -Condition ($aiTemplate -match "Tool And Change Boundaries") -Message "AI guidance should record tool and change boundaries."
    Assert-True -Condition ($aiTemplate -match "Separate commands already verified") -Message "AI guidance should separate performed and future validation."

    $promptQuality = Get-Content -LiteralPath (Join-Path $repoRoot "docs/prompt-quality.md") -Raw
    $bannedPatterns = Get-Content -LiteralPath (Join-Path $repoRoot "docs/banned-output-patterns.md") -Raw
    $languageRules = Get-Content -LiteralPath (Join-Path $repoRoot "docs/language-rule-packs.md") -Raw
    $readme = Get-Content -LiteralPath (Join-Path $repoRoot "README.md") -Raw
    Assert-True -Condition ($promptQuality -match "Execution And Evidence Contract") -Message "Prompt quality docs should define the execution contract."
    Assert-True -Condition ($bannedPatterns -match "pseudo function calls") -Message "Banned patterns should reject printed tool syntax."
    Assert-True -Condition ($languageRules -match "evidence-gated \.NET, ASP.NET Core, and API rules") -Message "Language rule docs should describe default rule loading accurately."
    Assert-True -Condition ($readme -match 'https://github\.com/hysel/haven-42/releases/tag/') -Message "README should link to a published release."
}
Invoke-PackTest "sample repository factory creates expected fixtures" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "sample-factory-test-$([guid]::NewGuid())"

    try {
        $scriptPath = Join-Path $repoRoot "scripts/generate-sample-repositories.ps1"
        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-OutputRoot", $tempRoot)
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Sample repository factory should succeed."
        Assert-True -Condition ($result.Output -match "Generated sample repositories") -Message "Sample factory should report generated output."

        $expectedFiles = @(
            "python-api/SAMPLE-METADATA.md",
            "python-api/pyproject.toml",
            "python-api/app/main.py",
            "python-api/tests/test_main.py",
            "typescript-frontend/package.json",
            "node-service/Dockerfile",
            "java-spring-api/pom.xml",
            "go-service/go.mod",
            "rust-cli/Cargo.toml",
            "iac-terraform-kubernetes/terraform/main.tf",
            "iac-terraform-kubernetes/k8s/deployment.yaml",
            "sql-migrations/schema/001_create_items.sql",
            "python-layered-api/app/service.py",
            "python-layered-api/tests/test_service.py",
            "typescript-service-medium/src/service.ts",
            "typescript-service-medium/tests/service.test.ts",
            "multi-language-platform/services/catalog/pom.xml",
            "multi-language-platform/workers/events/go.mod",
            "multi-language-platform/tools/manifest/Cargo.toml",
            "multi-language-platform/database/schema/001_catalog.sql",
            "multi-language-platform/infrastructure/terraform/main.tf",
            "multi-language-platform/infrastructure/k8s/catalog.yaml"
        )

        foreach ($relativePath in $expectedFiles) {
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $tempRoot $relativePath)) -Message "Expected generated file is missing: $relativePath"
        }


        $pythonReadme = Get-Content -LiteralPath (Join-Path $tempRoot "python-api/README.md") -Raw
        $pythonProject = Get-Content -LiteralPath (Join-Path $tempRoot "python-api/pyproject.toml") -Raw
        $pythonMain = Get-Content -LiteralPath (Join-Path $tempRoot "python-api/app/main.py") -Raw
        Assert-True -Condition ($pythonReadme -match "# Python API Sample") -Message "Python sample README should have the expected heading."
        Assert-True -Condition ($pythonReadme -match "python -m pytest") -Message "Python sample README should include pytest command guidance."
        Assert-True -Condition ($pythonProject -match "\[project\]") -Message "Python sample should include pyproject metadata."
        Assert-True -Condition ($pythonProject -match "\[tool\.pytest\.ini_options\]") -Message "Python sample should include pytest metadata."
        Assert-True -Condition ($pythonReadme -notmatch "Write-SampleFile") -Message "Python sample README should not leak factory script text."
        Assert-True -Condition ($pythonReadme -notmatch "@['`"]|['`"]@") -Message "Python sample README should not leak here-string markers."
        Assert-True -Condition ($pythonMain -notmatch "Write-SampleFile") -Message "Python sample source should not leak factory script text."
        $listResult = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-List")
        Assert-Equal -Actual $listResult.ExitCode -Expected 0 -Message "Sample repository factory list mode should succeed."
        Assert-True -Condition ($listResult.Output -match "python-api") -Message "List output should include python-api."
        Assert-True -Condition ($listResult.Output -match "sql-migrations") -Message "List output should include sql-migrations."
        Assert-True -Condition ($listResult.Output -match "python-layered-api") -Message "List output should include python-layered-api."
        Assert-True -Condition ($listResult.Output -match "typescript-service-medium") -Message "List output should include typescript-service-medium."
        Assert-True -Condition ($listResult.Output -match "multi-language-platform") -Message "List output should include multi-language-platform."

        $rerunResult = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-OutputRoot", $tempRoot)
        Assert-True -Condition ($rerunResult.ExitCode -ne 0) -Message "Sample repository factory should refuse to overwrite without -Force."
        Assert-True -Condition ($rerunResult.Output -match "overwrite generated samples") -Message "Overwrite refusal should explain how to overwrite generated samples."

        $runtimeContextScript = Join-Path $repoRoot "scripts/generate-runtime-context.ps1"
        $contextTargets = @(
            @{ Name = "typescript-frontend"; Expected = @("SAMPLE-METADATA.md", "tsconfig.json", "src/App.tsx") },
            @{ Name = "node-service"; Expected = @("package.json", "Dockerfile", "src/server.js") },
            @{ Name = "iac-terraform-kubernetes"; Expected = @("terraform/main.tf", "k8s/deployment.yaml", ".github/workflows/validate.yml") },
            @{ Name = "sql-migrations"; Expected = @("schema/001_create_items.sql", "migrations/002_add_item_status.sql", "seeds/items.sql") }
            @{ Name = "python-layered-api"; Expected = @("pyproject.toml", "app/service.py", "tests/test_service.py", "SCENARIO.md") }
            @{ Name = "typescript-service-medium"; Expected = @("tsconfig.json", "src/service.ts", "tests/service.test.ts", "SCENARIO.md") }
            @{ Name = "multi-language-platform"; Expected = @("services/catalog/pom.xml", "workers/events/go.mod", "tools/manifest/Cargo.toml", "database/schema/001_catalog.sql", "infrastructure/terraform/main.tf", "SCENARIO.md") }
        )

        foreach ($contextTarget in $contextTargets) {
            $samplePath = Join-Path $tempRoot $contextTarget.Name
            $contextPath = Join-Path $tempRoot "$($contextTarget.Name)-runtime-context.md"
            $contextResult = Invoke-CommandCapture -FilePath $runtimeContextScript -Arguments @("-TargetRepo", $samplePath, "-OutputPath", $contextPath)
            Assert-Equal -Actual $contextResult.ExitCode -Expected 0 -Message "Runtime context generation should succeed for $($contextTarget.Name)."
            $context = Get-Content -LiteralPath $contextPath -Raw
            Assert-True -Condition ($context -match "Source Files") -Message "Runtime context should include language-neutral source files section."
            Assert-True -Condition ($context -match "Sample Metadata") -Message "Runtime context should include sample metadata excerpts."
            foreach ($expectedSignal in $contextTarget.Expected) {
                Assert-True -Condition ($context -match [regex]::Escape($expectedSignal)) -Message "Runtime context for $($contextTarget.Name) should include $expectedSignal."
            }
        }
        $forceResult = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-OutputRoot", $tempRoot, "-Force")
        Assert-Equal -Actual $forceResult.ExitCode -Expected 0 -Message "Sample repository factory should overwrite with -Force."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "medium language workflow matrix is complete and evidence-gated" {
    $matrixPath = Join-Path $repoRoot "config/language-workflow-validation-matrix.json"
    $docPath = Join-Path $repoRoot "docs/language-workflow-validation-matrix.md"
    $runnerPath = Join-Path $repoRoot "scripts/run-language-workflow-matrix.ps1"
    $sharedRunnerPath = Join-Path $repoRoot "scripts/run-language-workflow-matrix.shared.sh"
    $linuxRunnerPath = Join-Path $repoRoot "scripts/run-language-workflow-matrix.linux.sh"
    $macosRunnerPath = Join-Path $repoRoot "scripts/run-language-workflow-matrix.macos.sh"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "language-matrix-test-$([guid]::NewGuid())"

    try {
        Assert-True -Condition (Test-Path -LiteralPath $matrixPath) -Message "Language workflow matrix should exist."
        Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Language workflow matrix docs should exist."
        Assert-True -Condition (Test-Path -LiteralPath $runnerPath) -Message "Language workflow matrix runner should exist."
        Assert-True -Condition (Test-Path -LiteralPath $sharedRunnerPath) -Message "Shared native language workflow matrix runner should exist."
        Assert-True -Condition (Test-Path -LiteralPath $linuxRunnerPath) -Message "Linux language workflow matrix wrapper should exist."
        Assert-True -Condition (Test-Path -LiteralPath $macosRunnerPath) -Message "macOS language workflow matrix wrapper should exist."

        $matrix = Get-Content -LiteralPath $matrixPath -Raw | ConvertFrom-Json
        $doc = Get-Content -LiteralPath $docPath -Raw
        $runner = Get-Content -LiteralPath $runnerPath -Raw
        $sharedRunner = Get-Content -LiteralPath $sharedRunnerPath -Raw
        $linuxRunner = Get-Content -LiteralPath $linuxRunnerPath -Raw
        $macosRunner = Get-Content -LiteralPath $macosRunnerPath -Raw
        $expectedRulePacks = @("python", "typescript", "java", "go", "rust", "sql", "infrastructure-as-code")
        $expectedOperations = @("repository-discovery", "implementation-plan", "code-review", "scoped-write")

        Assert-Equal -Actual $matrix.schemaVersion -Expected 1 -Message "Language workflow matrix schema should remain stable."
        Assert-Equal -Actual @($matrix.entries).Count -Expected 7 -Message "Language workflow matrix should cover all optional rule packs."
        foreach ($operation in $expectedOperations) {
            Assert-True -Condition ($operation -in @($matrix.requiredOperations)) -Message "Matrix should require operation $operation."
        }

        $generateResult = Invoke-CommandCapture -FilePath (Join-Path $repoRoot "scripts/generate-sample-repositories.ps1") -Arguments @("-OutputRoot", $tempRoot)
        Assert-Equal -Actual $generateResult.ExitCode -Expected 0 -Message "Medium samples should generate for matrix validation."

        $validatedCells = 0
        $failedCells = 0
        foreach ($entry in $matrix.entries) {
            Assert-True -Condition ($entry.rulePackId -in $expectedRulePacks) -Message "Unexpected rule pack in matrix: $($entry.rulePackId)"
            Assert-Equal -Actual $entry.fixtureComplexity -Expected "medium" -Message "$($entry.rulePackId) should use a medium fixture."
            Assert-Equal -Actual $entry.fixtureStatus -Expected "static-validated" -Message "$($entry.rulePackId) fixture should be statically validated."
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $entry.rulePackPath)) -Message "Rule pack path should exist: $($entry.rulePackPath)"

            $samplePath = Join-Path $tempRoot $entry.sample
            Assert-True -Condition (Test-Path -LiteralPath $samplePath) -Message "Matrix sample should be generated: $($entry.sample)"
            foreach ($evidenceFile in $entry.evidenceFiles) {
                Assert-True -Condition (Test-Path -LiteralPath (Join-Path $samplePath $evidenceFile)) -Message "$($entry.sample) should include $evidenceFile."
            }
            foreach ($operation in $expectedOperations) {
                $status = $entry.operations.$operation
                Assert-True -Condition ($status -in @("validated", "failed-model-validation")) -Message "$($entry.rulePackId) $operation should have an evidence-backed status."
                if ($status -eq "validated") { $validatedCells++ } else { $failedCells++ }

                if ($operation -eq "scoped-write") {
                    $writeEvidence = $entry.operationEvidence.'scoped-write'
                    Assert-True -Condition (Test-Path -LiteralPath (Join-Path $samplePath $writeEvidence.targetFile)) -Message "$($entry.rulePackId) scoped-write target should exist."
                    Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($writeEvidence.marker)) -Message "$($entry.rulePackId) scoped-write marker should be explicit."
                }
                else {
                    foreach ($operationFile in @($entry.operationEvidence.$operation)) {
                        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $samplePath $operationFile)) -Message "$($entry.rulePackId) $operation evidence should exist: $operationFile"
                    }
                }
            }

            Assert-Equal -Actual @($entry.operationModels.PSObject.Properties.Name).Count -Expected 4 -Message "$($entry.rulePackId) should record an evidence-backed model for every operation."

            $profileJson = (& (Join-Path $repoRoot "scripts/get-project-profile.ps1") -TargetRepo $samplePath -AsJson | Out-String).Trim()
            $profile = $profileJson | ConvertFrom-Json
            Assert-True -Condition ($entry.rulePackId -in @($profile.SelectedRulePackIds)) -Message "$($entry.sample) should activate $($entry.rulePackId)."
            Assert-True -Condition ($profileJson -notmatch [regex]::Escape($tempRoot)) -Message "Matrix classification should not expose local paths."
        }

        Assert-Equal -Actual $validatedCells -Expected 28 -Message "Composite matrix evidence should validate every required cell."
        Assert-Equal -Actual $failedCells -Expected 0 -Message "Composite matrix evidence should not retain failed cells."
        Assert-Equal -Actual $matrix.latestValidation.surfaceVersion -Expected "1.5.47" -Message "Latest matrix evidence should record the Continue CLI version."
        Assert-True -Condition ("devstral-small-2:24b" -in @($matrix.latestValidation.models)) -Message "Latest matrix evidence should record the default model."
        Assert-True -Condition ("qwen3.5:35b" -in @($matrix.latestValidation.models)) -Message "Latest matrix evidence should record the TypeScript write model."
        $nativeEvidence = @($matrix.nativeOperatingSystemEvidence)
        Assert-Equal -Actual $nativeEvidence.Count -Expected 4 -Message "Matrix should retain the completed Linux and macOS evidence records."
        $linuxEvidence = @($nativeEvidence | Where-Object { $_.operatingSystem -like "Linux *" })
        $macosEvidence = @($nativeEvidence | Where-Object { $_.operatingSystem -eq "macOS (Apple Silicon)" })
        Assert-Equal -Actual $linuxEvidence.Count -Expected 2 -Message "Matrix should retain the completed Linux evidence records."
        Assert-Equal -Actual $macosEvidence.Count -Expected 2 -Message "Matrix should retain the completed macOS evidence records."
        Assert-True -Condition (@($macosEvidence | Where-Object { $_.model -eq "qwen3.5:9b" -and $_.validatedCells -eq 4 -and $_.failedCells -eq 0 }).Count -eq 1) -Message "macOS evidence should retain the Qwen Python smoke validation."
        Assert-True -Condition (@($macosEvidence | Where-Object { $_.model -eq "devstral-small-2:24b" -and $_.validatedCells -eq 28 -and $_.failedCells -eq 0 }).Count -eq 1) -Message "macOS evidence should retain the complete Devstral validation."
        foreach ($item in $nativeEvidence) {
            Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($item.evidenceDocument)) -Message "Native evidence should link its sanitized evidence document."
        }

        Assert-True -Condition ($doc -match "Static fixture success alone never promotes") -Message "Matrix docs should prevent static evidence from promoting model support."
        Assert-True -Condition ($doc -match "external Git diff") -Message "Matrix docs should require external diff verification for scoped writes."
        Assert-True -Condition ($doc -match "28 of 28") -Message "Matrix docs should summarize the latest exact result."
        Assert-True -Condition ($doc -match "Native Linux and macOS runners are available") -Message "Matrix docs should describe native runner availability."
        Assert-True -Condition ($doc -match "Native Linux Evidence") -Message "Matrix docs should record the completed Linux evidence."
        Assert-True -Condition ($runner -match "--readonly") -Message "Matrix runner should separate read-only mode."
        Assert-True -Condition ($runner -match "--auto") -Message "Matrix runner should use explicit approved-write mode."
        Assert-True -Condition ($sharedRunner -match "--readonly") -Message "Shared native matrix runner should separate read-only mode."
        Assert-True -Condition ($sharedRunner -match "--auto") -Message "Shared native matrix runner should use explicit approved-write mode."
        Assert-True -Condition ($sharedRunner -match "unload_models") -Message "Shared native matrix runner should support unloading models."
        Assert-True -Condition ($sharedRunner -match "UNREAD_SOURCE_CLAIM") -Message "Shared native matrix runner should reject reviews that admit source was not read."
        Assert-True -Condition ($sharedRunner -match "Use the available read tools to open every named evidence file") -Message "Shared native matrix runner should require actual file reads before analysis."
        Assert-True -Condition ($sharedRunner -match "trap handle_interruption HUP INT TERM") -Message "Shared native matrix runner should release models when interrupted."
        Assert-True -Condition ($sharedRunner -match "--allow-loaded-models") -Message "Shared native matrix runner should require an explicit override for an already loaded Ollama model."
        Assert-True -Condition ($runner -match "AllowLoadedModels") -Message "Windows matrix runner should require an explicit override for an already loaded Ollama model."
        Assert-True -Condition ($linuxRunner -match "run-language-workflow-matrix.shared.sh") -Message "Linux wrapper should delegate to the shared runner."
        Assert-True -Condition ($macosRunner -match "run-language-workflow-matrix.shared.sh") -Message "macOS wrapper should delegate to the shared runner."
        Assert-True -Condition ($runner -match "git -C .* diff --name-only") -Message "Matrix runner should externally verify changed files."
        Assert-True -Condition ($runner -match "ConvertTo-SanitizedOutput") -Message "Matrix runner should sanitize committed evidence."
        Assert-True -Condition ($runner -match "UnloadAfterRun") -Message "Matrix runner should support unloading tested models."
        Assert-True -Condition ($runner -match "UNREAD_SOURCE_CLAIM") -Message "Windows matrix runner should reject reviews that admit source was not read."
        Assert-True -Condition ($runner -match "Use the available read tools to open every named evidence file") -Message "Windows matrix runner should require actual file reads before analysis."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "review prompts require filename fidelity gates" {
    $promptNames = @(
        "architecture-review.md",
        "bug-investigation.md",
        "code-review.md",
        "documentation.md",
        "implementation-plan.md",
        "performance-review.md",
        "product-manager.md",
        "refactoring-planner.md",
        "release-readiness.md",
        "repository-discovery.md",
        "security-review.md",
        "ai-framework-self-review.md"
    )

    foreach ($promptName in $promptNames) {
        $promptPath = Join-Path $repoRoot ".continue/prompts/$promptName"
        $prompt = Get-Content -LiteralPath $promptPath -Raw
        Assert-True -Condition ($prompt -match "Filename Fidelity Gate") -Message "$promptName should include the filename fidelity gate."
        Assert-True -Condition ($prompt -match "only source of truth") -Message "$promptName should treat inspected context as the source of truth."
        Assert-True -Condition ($prompt -match "engineering pack's own files") -Message "$promptName should not assume pack-local files exist in the reviewed repository."
        Assert-True -Condition ($prompt -match "recommended new file") -Message "$promptName should label missing files as recommended new files."
        Assert-True -Condition ($prompt -match "unconfirmed filename") -Message "$promptName should label uncertain filenames."
    }
}
Invoke-PackTest "prompt quality guardrails require filename fidelity and sourced lifecycle claims" {
    $legacyPromptPath = Join-Path $repoRoot ".continue/prompts/legacy-dotnet-dependency-migration.md"
    $repositoryPromptPath = Join-Path $repoRoot ".continue/prompts/repository-discovery.md"
    $promptQualityPath = Join-Path $repoRoot "docs/prompt-quality.md"
    $bannedPatternsPath = Join-Path $repoRoot "docs/banned-output-patterns.md"

    $legacyPrompt = Get-Content -LiteralPath $legacyPromptPath -Raw
    $repositoryPrompt = Get-Content -LiteralPath $repositoryPromptPath -Raw
    $promptQuality = Get-Content -LiteralPath $promptQualityPath -Raw
    $bannedPatterns = Get-Content -LiteralPath $bannedPatternsPath -Raw

    Assert-True -Condition ($legacyPrompt -match "exact filenames") -Message "Legacy migration prompt should require exact inspected filenames."
    Assert-True -Condition ($legacyPrompt -match "Do not invent or normalize filenames") -Message "Legacy migration prompt should ban filename invention."
    Assert-True -Condition ($legacyPrompt -match "Do not combine a basename") -Message "Legacy migration prompt should ban mixed filename synthesis."
    Assert-True -Condition ($legacyPrompt -match "Evidence Files") -Message "Legacy migration prompt should require evidence file output."
    Assert-True -Condition ($legacyPrompt -match "requires current-source verification") -Message "Legacy migration prompt should require verification for unsupported compatibility claims."
    Assert-True -Condition ($legacyPrompt -match "lifecycle/support claims") -Message "Legacy migration prompt should constrain lifecycle/support claims."
    Assert-True -Condition ($legacyPrompt -match "verify with current vendor documentation") -Message "Legacy migration prompt should require current vendor verification when evidence is missing."
    Assert-True -Condition ($repositoryPrompt -match "Use exact filenames") -Message "Repository discovery prompt should require exact filenames."
    Assert-True -Condition ($repositoryPrompt -match "filename-fidelity gate") -Message "Repository discovery prompt should require a filename-fidelity gate."
    Assert-True -Condition ($repositoryPrompt -match "Do not combine a basename") -Message "Repository discovery prompt should ban mixed filename synthesis."
    Assert-True -Condition ($repositoryPrompt -match "label it as unconfirmed") -Message "Repository discovery prompt should label unconfirmed filenames."
    Assert-True -Condition ($promptQuality -match "Use exact filenames") -Message "Prompt quality doc should include filename fidelity."
    Assert-True -Condition ($promptQuality -match "lifecycle/support claims") -Message "Prompt quality doc should cover sourced lifecycle/support claims."
    Assert-True -Condition ($promptQuality -match "Do not combine a basename") -Message "Prompt quality doc should ban mixed filename synthesis."
    Assert-True -Condition ($bannedPatterns -match "Invents, normalizes, or alters") -Message "Banned output patterns should reject altered filenames."
    Assert-True -Condition ($bannedPatterns -match "Combines a basename") -Message "Banned output patterns should reject mixed filename synthesis."
    Assert-True -Condition ($bannedPatterns -match "support-lifecycle claims") -Message "Banned output patterns should reject unsupported lifecycle claims."
}

Invoke-PackTest "tool-use docs define platform-aware approved write behavior" {
    $generalRulePath = Join-Path $repoRoot ".continue/rules/general.md"
    $toolModesPath = Join-Path $repoRoot "docs/tool-use-modes.md"
    $approvedChangesPath = Join-Path $repoRoot "docs/approved-tool-backed-changes.md"
    $readmePath = Join-Path $repoRoot "README.md"

    $generalRule = Get-Content -LiteralPath $generalRulePath -Raw
    $toolModes = Get-Content -LiteralPath $toolModesPath -Raw
    $approvedChanges = Get-Content -LiteralPath $approvedChangesPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw

    Assert-True -Condition ($generalRule -match "Match commands to the user's active operating system and shell") -Message "General rules should require platform-aware command selection."
    Assert-True -Condition ($generalRule -match "READ_TOOLS_UNAVAILABLE") -Message "General rules should require a clear read-tool failure signal."
    Assert-True -Condition ($generalRule -match "WRITE_NOT_APPLIED") -Message "General rules should require a clear write-not-applied signal."
    Assert-True -Condition ($generalRule -match "PATH_AMBIGUOUS") -Message "General rules should require ambiguous path failure reporting."
    Assert-True -Condition ($generalRule -match "WORKSPACE_UNAVAILABLE") -Message "General rules should require workspace discovery failure reporting."
    Assert-True -Condition ($generalRule -match "APPLY_TARGET_MISMATCH") -Message "General rules should require apply target mismatch reporting."
    Assert-True -Condition ($generalRule -match "create_new_file") -Message "General rules should cover duplicate approval mitigation for create_new_file."
    Assert-True -Condition ($generalRule -match "edit_file") -Message "General rules should reject printed edit-call text without applied changes."
    Assert-True -Condition ($generalRule -match "Keep validation labels consistent with evidence") -Message "General rules should require status/failure consistency."
    Assert-True -Condition ($generalRule -match "no file is open") -Message "General rules should handle no-active-file workspace discovery."
    Assert-True -Condition ($generalRule -match "src/main\.py") -Message "General rules should guard against unrelated apply targets."
    Assert-True -Condition ($generalRule -match "current workspace root") -Message "General rules should define current workspace root path resolution."
    Assert-True -Condition ($generalRule -match "src/README\.md") -Message "General rules should guard against wrong-folder README creation."
    Assert-True -Condition ($generalRule -match "git diff") -Message "General rules should require diff verification after edits."
    Assert-True -Condition ($generalRule -match "external shell or git check") -Message "General rules should require external write verification for readiness."
    Assert-True -Condition ($generalRule -match "typical") -Message "General rules should forbid typical-pattern implementation guesses."
    Assert-True -Condition ($generalRule -match "Select-String") -Message "General rules should include PowerShell-native search guidance."
    Assert-True -Condition ($generalRule -match "write tools are unavailable") -Message "General rules should require clear write-tool failure reporting."
    Assert-True -Condition ($generalRule -match "I can't directly edit files") -Message "General rules should prohibit false refusal-to-edit responses."
    Assert-True -Condition ($toolModes -match "Platform-Aware Commands") -Message "Tool-use docs should include platform-aware command guidance."
    Assert-True -Condition ($toolModes -match "READ_TOOLS_UNAVAILABLE") -Message "Tool-use docs should define the read-tools unavailable signal."
    Assert-True -Condition ($toolModes -match "WRITE_TOOLS_UNAVAILABLE") -Message "Tool-use docs should define the write-tools unavailable signal."
    Assert-True -Condition ($toolModes -match "WRITE_NOT_APPLIED") -Message "Tool-use docs should define the write-not-applied signal."
    Assert-True -Condition ($toolModes -match "PATH_AMBIGUOUS") -Message "Tool-use docs should define the ambiguous target path signal."
    Assert-True -Condition ($toolModes -match "WORKSPACE_UNAVAILABLE") -Message "Tool-use docs should define workspace discovery failure."
    Assert-True -Condition ($toolModes -match "APPLY_TARGET_MISMATCH") -Message "Tool-use docs should define apply target mismatch."
    Assert-True -Condition ($toolModes -match "create_new_file") -Message "Tool-use docs should include create_new_file guidance for existing-file validation."
    Assert-True -Condition ($toolModes -match "DUPLICATE_APPROVALS") -Message "Tool-use docs should define duplicate approval handling."
    Assert-True -Condition ($toolModes -match "DUPLICATE_CONTENT") -Message "Tool-use docs should define duplicate content handling."
    Assert-True -Condition ($toolModes -match "opened repository root or current folder") -Message "Tool-use docs should require current-folder path resolution."
    Assert-True -Condition ($toolModes -match "continue-agent-write-test\.md") -Message "Tool-use docs should include approved-write smoke test."
    Assert-True -Condition ($toolModes -match "Assistant-only readback is not enough") -Message "Tool-use docs should require external verification beyond assistant readback."
    Assert-True -Condition ($toolModes -match "Test-Path") -Message "Tool-use docs should include Windows write verification."
    Assert-True -Condition ($toolModes -match "test -f") -Message "Tool-use docs should include Linux/macOS write verification."
    Assert-True -Condition ($approvedChanges -match "Safe write smoke-test prompt") -Message "Approved changes docs should include write smoke-test prompt."
    Assert-True -Condition ($approvedChanges -match "PATH_AMBIGUOUS") -Message "Approved changes docs should cover ambiguous target paths."
    Assert-True -Condition ($approvedChanges -match "git diff") -Message "Approved changes docs should require diff inspection."
    Assert-True -Condition ($approvedChanges -match "Assistant-only readback is not enough") -Message "Approved changes docs should require external write verification."
    Assert-True -Condition ($approvedChanges -match "Test-Path") -Message "Approved changes docs should include Windows write verification."
    Assert-True -Condition ($approvedChanges -match "test -f") -Message "Approved changes docs should include Linux/macOS write verification."
    Assert-True -Condition ($approvedChanges -match "Remove-Item") -Message "Approved changes docs should include Windows cleanup."
    Assert-True -Condition ($engineeringIndex -match "docs/tool-use-modes.md") -Message "Engineering index should link tool-use guidance."
    Assert-True -Condition ($engineeringIndex -match "docs/setup-paths.md") -Message "Engineering index should link setup-path guidance."

    $troubleshootingPath = Join-Path $repoRoot "docs/troubleshooting.md"
    $troubleshooting = Get-Content -LiteralPath $troubleshootingPath -Raw
    Assert-True -Condition ($troubleshooting -match "Agent Says It Cannot Edit Files") -Message "Troubleshooting should cover refusal-to-edit behavior."
    Assert-True -Condition ($troubleshooting -match "WRITE_TOOLS_UNAVAILABLE") -Message "Troubleshooting should document the write-tools unavailable signal."
    Assert-True -Condition ($troubleshooting -match "Agent Lists Files But Cannot Read Or Edit Them") -Message "Troubleshooting should cover partial tool-access failure."
    Assert-True -Condition ($troubleshooting -match "READ_TOOLS_UNAVAILABLE") -Message "Troubleshooting should document the read-tools unavailable signal."
    Assert-True -Condition ($troubleshooting -match "Agent Claims A Change But Git Diff Is Empty") -Message "Troubleshooting should cover claimed-but-missing writes."
    Assert-True -Condition ($troubleshooting -match "WRITE_NOT_APPLIED") -Message "Troubleshooting should document the write-not-applied signal."
    Assert-True -Condition ($troubleshooting -match "Test-Path") -Message "Troubleshooting should include external file existence verification."
    Assert-True -Condition ($troubleshooting -match "Assistant-only readback is not enough") -Message "Troubleshooting should warn against assistant-only readback."
    Assert-True -Condition ($troubleshooting -match "Agent Creates A File In The Wrong Folder") -Message "Troubleshooting should cover wrong-folder file creation."
    Assert-True -Condition ($troubleshooting -match "PATH_AMBIGUOUS") -Message "Troubleshooting should document ambiguous target path handling."
    Assert-True -Condition ($troubleshooting -match "Agent Says No File Is Open And Asks For A Path") -Message "Troubleshooting should cover no-active-file path requests."
    Assert-True -Condition ($troubleshooting -match "WORKSPACE_UNAVAILABLE") -Message "Troubleshooting should document workspace discovery failure handling."
    Assert-True -Condition ($troubleshooting -match "Apply Target Does Not Match The Requested File") -Message "Troubleshooting should cover apply target mismatches."
    Assert-True -Condition ($troubleshooting -match "APPLY_TARGET_MISMATCH") -Message "Troubleshooting should document apply target mismatch handling."
    Assert-True -Condition ($troubleshooting -match "Duplicate Approval Prompts Or Duplicate Content") -Message "Troubleshooting should cover duplicate approval prompts."
    Assert-True -Condition ($troubleshooting -match "DUPLICATE_APPROVALS") -Message "Troubleshooting should document duplicate approval handling."
    Assert-True -Condition ($troubleshooting -match "DUPLICATE_CONTENT") -Message "Troubleshooting should document duplicate content handling."
    Assert-True -Condition ($troubleshooting -match "edit_file") -Message "Troubleshooting should cover printed edit-call text without a diff."
    Assert-True -Condition ($troubleshooting -match "read-only listing only") -Message "Troubleshooting should classify list-only access separately from validated reads."

    $localModelSelectionPath = Join-Path $repoRoot "docs/local-model-selection.md"
    $localModelSelection = Get-Content -LiteralPath $localModelSelectionPath -Raw
    Assert-True -Condition ($localModelSelection -match "Model Lanes") -Message "Local model selection docs should include model lanes guidance."
    Assert-True -Condition ($localModelSelection -match "Why These Profiles") -Message "Local model selection docs should explain why the default profiles were chosen."
    Assert-True -Condition ($localModelSelection -match "WRITE SAFE") -Message "Local model selection docs should describe WRITE SAFE lane."
    Assert-True -Condition ($localModelSelection -match "PLAN ONLY") -Message "Local model selection docs should describe PLAN ONLY lane."
    Assert-True -Condition ($localModelSelection -match "DEEP REVIEW") -Message "Local model selection docs should describe DEEP REVIEW lane."
    Assert-True -Condition ($localModelSelection -match "edit.*apply") -Message "Local model selection docs should explain edit/apply lane restrictions."
}

Invoke-PackTest "Continue file references are relative and resolvable" {
    $configPath = Join-Path $repoRoot ".continue/config.yaml"
    $config = Get-Content -LiteralPath $configPath -Raw
    $fileRefs = [regex]::Matches($config, "file://\.\/([^`r`n]+)") | ForEach-Object {
        $_.Groups[1].Value.Trim()
    }

    Assert-True -Condition ($fileRefs.Count -gt 0) -Message "Config should include local file references."

    foreach ($ref in $fileRefs) {
        Assert-True -Condition (-not (Test-HavenPathFullyQualified $ref)) -Message "File reference should not be absolute: $ref"
        Assert-True -Condition ($ref -notmatch "(^|/)\.\.(/|$)") -Message "File reference should not traverse outside .continue: $ref"

        $target = Join-Path (Join-Path $repoRoot ".continue") $ref
        Assert-True -Condition (Test-Path -LiteralPath $target) -Message "File reference does not resolve: $ref"
    }
}

Invoke-PackTest "runtime context generation captures useful files and excludes build output" {
    $tempRepo = Join-Path $repoRoot "runtime-validation-output/context-parent-git-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path (Join-Path $tempRepo "src") | Out-Null
        New-Item -ItemType Directory -Force -Path (Join-Path $tempRepo "bin") | Out-Null

        "# Sample" | Set-Content -LiteralPath (Join-Path $tempRepo "README.md")
        "public class App { }" | Set-Content -LiteralPath (Join-Path $tempRepo "src/App.cs")
        "public class BuildOutput { }" | Set-Content -LiteralPath (Join-Path $tempRepo "bin/Ignored.cs")
        "<Project Sdk=`"Microsoft.NET.Sdk`" />" | Set-Content -LiteralPath (Join-Path $tempRepo "Sample.csproj")
        "{`"scripts`":{`"test`":`"vitest run`"}}" | Set-Content -LiteralPath (Join-Path $tempRepo "package.json")

        $outputPath = Join-Path $tempRepo "runtime-context.md"
        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/generate-runtime-context.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-OutputPath", $outputPath)

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Runtime context generation should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $outputPath) -Message "Runtime context file should be created."

        $context = Get-Content -LiteralPath $outputPath -Raw
        Assert-True -Condition ($context -match "# Runtime Repository Context") -Message "Runtime context should include the expected title."
        Assert-True -Condition ($context -match "README.md") -Message "Runtime context should include top-level docs."
        Assert-True -Condition ($context -match "src/App.cs") -Message "Runtime context should include source files."
        Assert-True -Condition ($context -notmatch "bin/Ignored.cs") -Message "Runtime context should exclude build output."
        Assert-True -Condition ($context -match "package.json") -Message "Runtime context should include package metadata files."
        Assert-True -Condition ($context -match "vitest run") -Message "Runtime context should include package metadata excerpts."
        Assert-True -Condition ($context -match "Not a git repository at the target root") -Message "Runtime context should not inherit parent repository git status."
        Assert-True -Condition ($context -notmatch "scripts/test-pack.ps1") -Message "Runtime context should not include parent repository tracked files."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "runtime context generation fails for missing target repository" {
    $missingPath = Join-Path ([System.IO.Path]::GetTempPath()) "continue-missing-repo-$([guid]::NewGuid())"
    $result = Invoke-CommandCapture `
        -FilePath (Join-Path $repoRoot "scripts/generate-runtime-context.ps1") `
        -Arguments @("-TargetRepo", $missingPath)

    Assert-True -Condition ($result.ExitCode -ne 0) -Message "Runtime context generation should fail for a missing target path."
    Assert-True -Condition ($result.Output -match "Target repository path does not exist") -Message "Missing target error should be reported."
}

Invoke-PackTest "runtime context generation accepts shell-friendly argument aliases" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-runtime-context-alias-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path (Join-Path $tempRepo "src") | Out-Null
        "# Sample" | Set-Content -LiteralPath (Join-Path $tempRepo "README.md")
        "public class App { }" | Set-Content -LiteralPath (Join-Path $tempRepo "src/App.cs")

        $outputPath = Join-Path $tempRepo "runtime-context.alias.md"
        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/generate-runtime-context.ps1") `
            -Arguments @("--target-repo", $tempRepo, "--output-path", $outputPath)

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Runtime context generation should accept shell-friendly aliases."
        Assert-True -Condition (Test-Path -LiteralPath $outputPath) -Message "Runtime context file should be created when aliases are used."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script dry run does not modify target repository" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-dry-run-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-DryRun")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install dry run should succeed."
        Assert-True -Condition ($result.Output -match "Dry run only") -Message "Dry-run output should identify that no files were changed."
        Assert-True -Condition ($result.Output -match "Detected project ecosystem") -Message "Dry-run output should report project classification."
        Assert-True -Condition ($result.Output -match "Would write \.continue/project-profile\.json") -Message "Dry-run output should report project profile activation."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRepo ".continue"))) -Message "Dry run should not create .continue."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script activates only evidence-backed project rule packs" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-project-profile-install-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null
        "[project]" | Set-Content -LiteralPath (Join-Path $tempRepo "pyproject.toml")

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-ModelLanes")
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Project-aware install should succeed."

        $profilePath = Join-Path $tempRepo ".continue/project-profile.json"
        $activePython = Join-Path $tempRepo ".continue/rules/active-language-python.md"
        $activeJava = Join-Path $tempRepo ".continue/rules/active-language-java.md"
        Assert-True -Condition (Test-Path -LiteralPath $profilePath) -Message "Installer should write the sanitized project profile."
        Assert-True -Condition (Test-Path -LiteralPath $activePython) -Message "Installer should activate the Python rule pack."
        Assert-True -Condition (-not (Test-Path -LiteralPath $activeJava)) -Message "Installer should not activate unmatched Java guidance."
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $tempRepo ".continue/config.local.yaml")) -Message "Model config generation should preserve project rule activation."

        $profileJson = Get-Content -LiteralPath $profilePath -Raw
        $profile = $profileJson | ConvertFrom-Json
        Assert-True -Condition ("python" -in @($profile.SelectedRulePackIds)) -Message "Installed project profile should select Python."
        Assert-True -Condition ($profileJson -notmatch [regex]::Escape($tempRepo)) -Message "Installed project profile should not record the target path."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script auto model config dry run is explicit" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-auto-model-dry-run-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-DryRun", "-AutoModelConfig")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install dry run with auto model config should succeed."
        Assert-True -Condition ($result.Output -match "Would generate \.continue/config\.local\.yaml") -Message "Dry run should explain local model config generation."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRepo ".continue"))) -Message "Dry run should not create .continue."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script read-only profile omits edit roles" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-read-only-profile-test-$([guid]::NewGuid())"
    $globalConfigPath = Join-Path $tempRepo "global-config.yaml"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-InstallProfile", "read-only", "-GlobalConfig", "-GlobalConfigPath", $globalConfigPath)

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install with read-only profile should succeed."

        $localConfigPath = Join-Path $tempRepo ".continue/config.local.yaml"
        Assert-True -Condition (Test-Path -LiteralPath $localConfigPath) -Message "Read-only profile should generate local config."
        Assert-True -Condition (Test-Path -LiteralPath $globalConfigPath) -Message "Read-only profile global config should be written."

        $localConfig = Get-Content -LiteralPath $localConfigPath -Raw
        $globalConfig = Get-Content -LiteralPath $globalConfigPath -Raw

        Assert-True -Condition ($localConfig -match "READ ONLY - qwen3\.5:9b") -Message "Read-only profile should include a read-only model lane."
        Assert-True -Condition ($localConfig -match "Ollama Nomic Embed") -Message "Read-only profile should keep embedding model."
        Assert-True -Condition ($localConfig -notmatch "- edit") -Message "Read-only profile should not include edit role."
        Assert-True -Condition ($localConfig -notmatch "- apply") -Message "Read-only profile should not include apply role."
        Assert-True -Condition ($globalConfig -match "READ ONLY - qwen3\.5:9b") -Message "Global config should use read-only profile when present."
        Assert-True -Condition ($globalConfig -notmatch "- edit") -Message "Global read-only config should not include edit role."
    } finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script approved-write profile maps to model lanes" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-approved-write-profile-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-InstallProfile", "approved-write")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install with approved-write profile should succeed."

        $localConfigPath = Join-Path $tempRepo ".continue/config.local.yaml"
        Assert-True -Condition (Test-Path -LiteralPath $localConfigPath) -Message "Approved-write profile should generate model lane config."

        $localConfig = Get-Content -LiteralPath $localConfigPath -Raw
        Assert-True -Condition ($localConfig -match "1 - WRITE SAFE - qwen3\.5:9b") -Message "Approved-write profile should include WRITE SAFE lane."
        Assert-True -Condition ($localConfig -match '(?s)1 - WRITE SAFE - qwen3\.5:9b.*roles:\s*\r?\n\s*- chat\s*\r?\n\s*- edit\s*\r?\n\s*- apply') -Message "Approved-write WRITE SAFE lane should include chat/edit/apply."
        Assert-True -Condition ($localConfig -notmatch '(?s)2 - PLAN ONLY - qwen3\.5:9b.*roles:.*- edit') -Message "Approved-write PLAN ONLY lane should stay read-only."
    } finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "install script model lanes generate scoped roles" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-model-lanes-test-$([guid]::NewGuid())"
    $globalConfigPath = Join-Path $tempRepo "global-config.yaml"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-ModelLanes", "-GlobalConfig", "-GlobalConfigPath", $globalConfigPath, "-GlobalConfigApiBase", "http://127.0.0.1:11434")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install with model lanes should succeed."

        $localConfigPath = Join-Path $tempRepo ".continue/config.local.yaml"
        Assert-True -Condition (Test-Path -LiteralPath $localConfigPath) -Message "Model lanes should generate local config."
        Assert-True -Condition (Test-Path -LiteralPath $globalConfigPath) -Message "Model lanes global config should be written."

        $localConfig = Get-Content -LiteralPath $localConfigPath -Raw
        $globalConfig = Get-Content -LiteralPath $globalConfigPath -Raw

        Assert-True -Condition ($localConfig -match "1 - WRITE SAFE - qwen3\.5:9b") -Message "Model lanes should include WRITE SAFE lane."
        Assert-True -Condition ($localConfig -match "2 - PLAN ONLY - qwen3\.5:9b") -Message "Model lanes should include simple-hardware PLAN ONLY lane."
        Assert-True -Condition ($localConfig -match "3 - DEEP REVIEW - qwen3\.5:9b") -Message "Model lanes should include simple-hardware DEEP REVIEW lane."
        Assert-True -Condition ($localConfig -match "Ollama Nomic Embed") -Message "Model lanes should keep a separate embedding model."
        Assert-True -Condition ($localConfig -notmatch "4 - ") -Message "Model lanes should include only three Agent lanes."
        Assert-True -Condition ($localConfig -notmatch "5 - ") -Message "Embedding should not be labeled as an Agent lane."
        Assert-True -Condition ($localConfig -match '(?s)1 - WRITE SAFE - qwen3\.5:9b.*roles:\s*\r?\n\s*- chat\s*\r?\n\s*- edit\s*\r?\n\s*- apply') -Message "WRITE SAFE lane should include chat/edit/apply roles."
        Assert-True -Condition ($localConfig -match '(?s)2 - PLAN ONLY - qwen3\.5:9b.*roles:\s*\r?\n\s*- chat') -Message "PLAN ONLY lane should include chat role."
        Assert-True -Condition ($localConfig -notmatch '(?s)2 - PLAN ONLY - qwen3\.5:9b.*roles:.*- edit') -Message "PLAN ONLY lane should not include edit role."
        Assert-True -Condition ($localConfig -notmatch '(?s)3 - DEEP REVIEW - qwen3\.5:9b.*roles:.*- apply') -Message "DEEP REVIEW lane should not include apply role."
        Assert-True -Condition ($globalConfig -match "apiBase: http://127\.0\.0\.1:11434") -Message "Global model lanes config should include requested apiBase."
    } finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "validated model installer updates local-only config" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-validated-model-test-$([guid]::NewGuid())"

    try {
        $targetContinue = Join-Path $tempRepo ".continue"
        New-Item -ItemType Directory -Force -Path $targetContinue | Out-Null
        Copy-Item -LiteralPath (Join-Path $repoRoot ".continue/config.yaml") -Destination (Join-Path $targetContinue "config.yaml")

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-validated-model.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-Model", "devstral-small-2:24b", "-Profile", "plan-only", "-NoPull")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Validated model installer should succeed without pulling when NoPull is set."

        $baseConfig = Get-Content -LiteralPath (Join-Path $targetContinue "config.yaml") -Raw
        $localConfigPath = Join-Path $targetContinue "config.local.yaml"
        $localConfig = Get-Content -LiteralPath $localConfigPath -Raw

        Assert-True -Condition ($baseConfig -notmatch "devstral-small-2:24b") -Message "Validated model installer should not modify shared config."
        Assert-True -Condition ($localConfig -match "2 - PLAN ONLY - devstral-small-2:24b") -Message "Validated model installer should update selected profile."
        Assert-True -Condition ($localConfig -match "1 - WRITE SAFE - qwen3\.5:9b") -Message "Validated model installer should preserve simple WRITE SAFE default."
        Assert-True -Condition ($localConfig -match "3 - DEEP REVIEW - qwen3\.5:9b") -Message "Validated model installer should preserve simple DEEP REVIEW default."
        Assert-True -Condition ($localConfig -match "Ollama Nomic Embed") -Message "Validated model installer should preserve embedding model."
    } finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "validated model installer dry run is local only" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-validated-model-dry-run-test-$([guid]::NewGuid())"

    try {
        $targetContinue = Join-Path $tempRepo ".continue"
        New-Item -ItemType Directory -Force -Path $targetContinue | Out-Null
        Copy-Item -LiteralPath (Join-Path $repoRoot ".continue/config.yaml") -Destination (Join-Path $targetContinue "config.yaml")

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-validated-model.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-Model", "qwen3-coder:30b", "-Profile", "deep-review", "-DryRun", "-NoPull")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Validated model installer dry run should succeed."
        Assert-True -Condition ($result.Output -match "Would install validated model") -Message "Dry run should describe selected model installation."
        Assert-True -Condition ($result.Output -match "Would write local-only config") -Message "Dry run should explain local-only config update."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $targetContinue "config.local.yaml"))) -Message "Dry run should not write local config."
    } finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script global config dry run is explicit" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-global-dry-run-test-$([guid]::NewGuid())"
    $globalConfigPath = Join-Path ([System.IO.Path]::GetTempPath()) "continue-global-config-dry-run-$([guid]::NewGuid()).yaml"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-DryRun", "-GlobalConfig", "-GlobalConfigPath", $globalConfigPath, "-GlobalConfigApiBase", "http://127.0.0.1:11434")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install dry run with global config should succeed."
        Assert-True -Condition ($result.Output -match "Would write global Continue config") -Message "Dry run should explain global config generation."
        Assert-True -Condition ($result.Output -match "Would omit rules from generated global config") -Message "Dry run should explain duplicate-rule-safe default."
        Assert-True -Condition (-not (Test-Path -LiteralPath $globalConfigPath)) -Message "Dry run should not create global config."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRepo ".continue"))) -Message "Dry run should not create .continue."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $globalConfigPath -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script backs up existing .continue and excludes local config" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-test-$([guid]::NewGuid())"

    try {
        $targetContinue = Join-Path $tempRepo ".continue"
        New-Item -ItemType Directory -Force -Path $targetContinue | Out-Null
        "old config" | Set-Content -LiteralPath (Join-Path $targetContinue "config.yaml")

        $sourceLocalConfig = Join-Path $repoRoot ".continue/config.local.test.yaml"
        "local: true" | Set-Content -LiteralPath $sourceLocalConfig

        try {
            $result = Invoke-CommandCapture `
                -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
                -Arguments @("-TargetRepo", $tempRepo)

            Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install should succeed."
            Assert-True -Condition ($result.Output -match "Install complete\.") -Message "Install success message should be present."
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $targetContinue "config.yaml")) -Message "Installed config should exist."
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $targetContinue "prompts/repository-discovery.md")) -Message "Installed prompts should exist."
            Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $targetContinue "config.local.test.yaml"))) -Message "Local config overrides should not be installed."

            $backupDirs = Get-ChildItem -LiteralPath $tempRepo -Force -Directory |
                Where-Object { $_.Name -like ".continue.backup-*" }
            Assert-Equal -Actual $backupDirs.Count -Expected 1 -Message "Install should create one backup folder."
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $backupDirs[0].FullName "config.yaml")) -Message "Backup should contain previous config."
        }
        finally {
            Remove-Item -LiteralPath $sourceLocalConfig -Force -ErrorAction SilentlyContinue
        }
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script writes global config with target references and omits rules by default" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-global-test-$([guid]::NewGuid())"
    $globalConfigPath = Join-Path ([System.IO.Path]::GetTempPath()) "continue-global-config-test-$([guid]::NewGuid()).yaml"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-GlobalConfig", "-GlobalConfigPath", $globalConfigPath, "-GlobalConfigApiBase", "http://127.0.0.1:11434")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install with global config should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $globalConfigPath) -Message "Global config should be created."

        $globalConfig = Get-Content -LiteralPath $globalConfigPath -Raw
        Assert-True -Condition ($globalConfig -match "Global Continue config generated") -Message "Global config should include generated header."
        Assert-True -Condition ($globalConfig -match "apiBase: http://127\.0\.0\.1:11434") -Message "Global config should include requested Ollama apiBase."
        Assert-True -Condition ($globalConfig -match "file://[A-Za-z]:/") -Message "Global config should use Continue-friendly Windows absolute file references."
        Assert-True -Condition ($globalConfig -notmatch "file:///[A-Za-z]:/") -Message "Global config should not use triple-slash Windows file references."
        Assert-True -Condition ($globalConfig -notmatch "rules/general\.md") -Message "Global config should omit rules by default to avoid duplicate-rule warnings."
        Assert-True -Condition ($globalConfig -notmatch "(?m)^rules:\s*$") -Message "Global config should not include a rules section by default."
        Assert-True -Condition ($globalConfig -match "prompts/repository-discovery\.md") -Message "Global config should reference installed prompts."
        Assert-True -Condition ($globalConfig -notmatch "file://\./") -Message "Global config should not keep project-relative file references."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $globalConfigPath -Force -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Filter "$(Split-Path -Leaf $globalConfigPath).backup-*" -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install script can include rules in global config by explicit opt-in" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-global-rules-test-$([guid]::NewGuid())"
    $globalConfigPath = Join-Path ([System.IO.Path]::GetTempPath()) "continue-global-config-rules-test-$([guid]::NewGuid()).yaml"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-GlobalConfig", "-GlobalConfigPath", $globalConfigPath, "-GlobalConfigIncludeRules")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install with global config rules opt-in should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $globalConfigPath) -Message "Global config should be created."

        $globalConfig = Get-Content -LiteralPath $globalConfigPath -Raw
        Assert-True -Condition ($globalConfig -match "(?m)^rules:\s*$") -Message "Global config should include rules section when explicitly requested."
        Assert-True -Condition ($globalConfig -match "rules/general\.md") -Message "Global config should reference installed rules when explicitly requested."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $globalConfigPath -Force -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath ([System.IO.Path]::GetTempPath()) -Filter "$(Split-Path -Leaf $globalConfigPath).backup-*" -ErrorAction SilentlyContinue |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }
}


Invoke-PackTest "install script supports centralized shared assets and global config" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "continue-shared-assets-test-$([guid]::NewGuid())"
    $tempRepo = Join-Path $tempRoot "target-repo"
    $sharedAssetsPath = Join-Path $tempRoot "shared-assets"
    $globalConfigPath = Join-Path $tempRoot "global-config.yaml"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $dryRun = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-SharedAssets", "-SharedAssetsPath", $sharedAssetsPath, "-GlobalConfigPath", $globalConfigPath, "-DryRun")

        Assert-Equal -Actual $dryRun.ExitCode -Expected 0 -Message "Shared-assets dry run should succeed."
        Assert-True -Condition ($dryRun.Output -match "Shared-assets mode is enabled") -Message "Dry run should identify shared-assets mode."
        Assert-True -Condition ($dryRun.Output -match "Would write global Continue config") -Message "Dry run should explain global config generation."
        Assert-True -Condition (-not (Test-Path -LiteralPath $sharedAssetsPath)) -Message "Dry run should not create shared assets."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRepo ".continue"))) -Message "Shared-assets dry run should not create project .continue."

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-SharedAssets", "-SharedAssetsPath", $sharedAssetsPath, "-GlobalConfigPath", $globalConfigPath, "-GlobalConfigApiBase", "http://127.0.0.1:11434")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Shared-assets install should succeed."
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $sharedAssetsPath "config.yaml")) -Message "Shared assets should include config.yaml."
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $sharedAssetsPath "prompts/repository-discovery.md")) -Message "Shared assets should include prompts."
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $sharedAssetsPath "templates/LegacyDotNetDependencyMigration.md")) -Message "Shared assets should include templates."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $sharedAssetsPath "config.local.yaml"))) -Message "Shared assets should not include local config overrides."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRepo ".continue"))) -Message "Shared-assets install should not create project .continue."
        Assert-True -Condition (Test-Path -LiteralPath $globalConfigPath) -Message "Shared-assets install should write global config."

        $globalConfig = Get-Content -LiteralPath $globalConfigPath -Raw
        $sharedUri = ($sharedAssetsPath -replace '\\', '/')
        Assert-True -Condition ($globalConfig -match [regex]::Escape("file://$sharedUri/prompts/repository-discovery.md")) -Message "Global config should point prompts at shared assets."
        Assert-True -Condition ($globalConfig -match "apiBase: http://127\.0\.0\.1:11434") -Message "Global config should include requested local Ollama API base."
        Assert-True -Condition ($globalConfig -notmatch "file://\./") -Message "Global config should not contain project-relative file references."
        Assert-True -Condition ($globalConfig -notmatch "(?m)^rules:\s*$") -Message "Global config should omit rules by default."
        Assert-True -Condition ($globalConfig -notmatch [regex]::Escape($tempRepo)) -Message "Global config should not point at the target repository in shared-assets mode."

        $invalid = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("-TargetRepo", $tempRepo, "-SharedAssets", "-SharedAssetsPath", (Join-Path $tempRoot "invalid-assets"), "-ModelLanes")

        Assert-True -Condition ($invalid.ExitCode -ne 0) -Message "Shared-assets mode should reject project-local model lane generation."
        Assert-True -Condition ($invalid.Output -match "Shared-assets mode currently supports reusable assets") -Message "Rejected shared-assets combination should explain the limitation."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "shared asset installer options are documented in scripts" {
    $psScript = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") -Raw
    $bashScript = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/install-continue-pack.shared.sh") -Raw

    Assert-True -Condition ($psScript -match "SharedAssets") -Message "PowerShell installer should expose SharedAssets."
    Assert-True -Condition ($psScript -match "shared-assets-path") -Message "PowerShell installer should expose shared-assets-path alias."
    Assert-True -Condition ($bashScript -match "--shared-assets") -Message "Bash installer should expose shared-assets."
    Assert-True -Condition ($bashScript -match "--shared-assets-path") -Message "Bash installer should expose shared-assets-path."
    Assert-True -Condition ($bashScript -match "LocalEngineeringAgentPack/assets") -Message "Bash installer should define a macOS shared asset default."
    Assert-True -Condition ($bashScript -match "haven-42/assets") -Message "Bash installer should define the Haven 42 Linux shared asset default."
}

Invoke-PackTest "install script refuses to target pack repository" {
    $result = Invoke-CommandCapture `
        -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
        -Arguments @("-TargetRepo", $repoRoot)

    Assert-True -Condition ($result.ExitCode -ne 0) -Message "Install should fail when targeting the pack repository."
    Assert-True -Condition ($result.Output -match "Target repository must be different") -Message "Expected self-targeting error should be reported."
}

Invoke-PackTest "install script accepts shell-friendly argument aliases" {
    $tempRepo = Join-Path ([System.IO.Path]::GetTempPath()) "continue-install-alias-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRepo | Out-Null

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/install-continue-pack.ps1") `
            -Arguments @("--target-repo", $tempRepo, "--dry-run", "--auto-model-config", "--global-config", "--global-config-path", (Join-Path $tempRepo "global-config.yaml"))

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Install dry run with shell-friendly aliases should succeed."
        Assert-True -Condition ($result.Output -match "Dry run only") -Message "Dry-run output should be present."
        Assert-True -Condition ($result.Output -match "Would generate \.continue/config\.local\.yaml") -Message "Auto model config alias should be accepted."
        Assert-True -Condition ($result.Output -match "Would write global Continue config") -Message "Global config alias should be accepted."
        Assert-True -Condition ($result.Output -match "Would omit rules from generated global config") -Message "Global config should default to omitting rules."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRepo ".continue"))) -Message "Alias dry run should not create .continue."
    }
    finally {
        Remove-Item -LiteralPath $tempRepo -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "install wrapper scripts exist and call shared Bash installer" {
    $wrappers = @(
        @{
            Name = "install-continue-pack.linux.sh"
            Target = "install-continue-pack.shared.sh"
        },
        @{
            Name = "install-continue-pack.macos.sh"
            Target = "install-continue-pack.shared.sh"
        },
        @{
            Name = "install-validated-model.linux.sh"
            Target = "install-validated-model.shared.sh"
        },
        @{
            Name = "install-validated-model.macos.sh"
            Target = "install-validated-model.shared.sh"
        }
    )

    foreach ($wrapper in $wrappers) {
        $wrapperPath = Join-Path $repoRoot "scripts/$($wrapper.Name)"
        Assert-True -Condition (Test-Path -LiteralPath $wrapperPath) -Message "$($wrapper.Name) should exist."

        $content = Get-Content -LiteralPath $wrapperPath -Raw
        Assert-True -Condition ($content -match [regex]::Escape($wrapper.Target)) -Message "$($wrapper.Name) should call the shared Bash installer."
        Assert-True -Condition ($content -notmatch "pwsh") -Message "$($wrapper.Name) should not require pwsh."
    }
}

Invoke-PackTest "shell wrapper scripts and hooks are executable in git" {
    $modeRows = & git -C $repoRoot ls-files -s "scripts/*.sh" ".githooks/pre-push" ".githooks/pre-commit"
    Assert-True -Condition ($LASTEXITCODE -eq 0) -Message "git ls-files should succeed for shell scripts."
    Assert-True -Condition ($modeRows.Count -gt 0) -Message "Repository should include shell scripts and hooks."

    foreach ($row in $modeRows) {
        $parts = $row -split "\s+"
        $mode = $parts[0]
        $path = $parts[-1]

        Assert-Equal -Actual $mode -Expected "100755" -Message "Shell script or hook should be executable in git: $path"
    }
}

Invoke-PackTest "runtime context and validation wrapper scripts call shared Bash scripts" {
    $wrappers = @(
        @{
            Name = "generate-runtime-context.linux.sh"
            Target = "generate-runtime-context.shared.sh"
        },
        @{
            Name = "generate-runtime-context.macos.sh"
            Target = "generate-runtime-context.shared.sh"
        },
        @{
            Name = "run-runtime-validation.linux.sh"
            Target = "run-runtime-validation.shared.sh"
        },
        @{
            Name = "run-runtime-validation.macos.sh"
            Target = "run-runtime-validation.shared.sh"
        },
        @{
            Name = "verify-runtime-output.linux.sh"
            Target = "verify-runtime-output.shared.sh"
        },
        @{
            Name = "verify-runtime-output.macos.sh"
            Target = "verify-runtime-output.shared.sh"
        },
        @{
            Name = "pull-local-agent-models.linux.sh"
            Target = "pull-local-agent-models.shared.sh"
        },
        @{
            Name = "pull-local-agent-models.macos.sh"
            Target = "pull-local-agent-models.shared.sh"
        },
        @{
            Name = "test-local-agent-models.linux.sh"
            Target = "test-local-agent-models.shared.sh"
        },
        @{
            Name = "test-local-agent-models.macos.sh"
            Target = "test-local-agent-models.shared.sh"
        },
        @{
            Name = "test-aider-cli-models.linux.sh"
            Target = "test-aider-cli-models.shared.sh"
        },
        @{
            Name = "test-aider-cli-models.macos.sh"
            Target = "test-aider-cli-models.shared.sh"
        },
        @{
            Name = "generate-sample-repositories.linux.sh"
            Target = "generate-sample-repositories.shared.sh"
        },
        @{
            Name = "generate-sample-repositories.macos.sh"
            Target = "generate-sample-repositories.shared.sh"
        },
        @{
            Name = "invoke-workflow.linux.sh"
            Target = "invoke-workflow.shared.sh"
        },
        @{
            Name = "invoke-workflow.macos.sh"
            Target = "invoke-workflow.shared.sh"
        }
    )

    foreach ($wrapper in $wrappers) {
        $wrapperPath = Join-Path $repoRoot "scripts/$($wrapper.Name)"
        Assert-True -Condition (Test-Path -LiteralPath $wrapperPath) -Message "$($wrapper.Name) should exist."

        $content = Get-Content -LiteralPath $wrapperPath -Raw
        Assert-True -Condition ($content -match [regex]::Escape($wrapper.Target)) -Message "$($wrapper.Name) should call $($wrapper.Target)."
        Assert-True -Condition ($content -notmatch "pwsh") -Message "$($wrapper.Name) should not require pwsh."
    }
}

Invoke-PackTest "validation and test wrapper scripts call shared Bash scripts" {
    $sharedValidatorPath = Join-Path $repoRoot "scripts/validate-pack.shared.sh"
    $sharedValidator = Get-Content -LiteralPath $sharedValidatorPath -Raw

    Assert-True -Condition ($sharedValidator -match "matches_text") -Message "Shared validator should use a helper for content regex checks."
    Assert-True -Condition ($sharedValidator -notmatch 'printf ''%s\\n'' "\$CONFIG_CONTENT" \| grep -E') -Message "Shared validator should avoid CONFIG_CONTENT printf/grep pipelines under pipefail."
    Assert-True -Condition ($sharedValidator -notmatch 'printf ''%s\\n'' "\$content" \| grep -Ei') -Message "Shared validator should avoid scanned-file printf/grep pipelines under pipefail."

    $wrappers = @(
        @{
            Name = "validate-pack.linux.sh"
            Target = "validate-pack.shared.sh"
        },
        @{
            Name = "validate-pack.macos.sh"
            Target = "validate-pack.shared.sh"
        },
        @{
            Name = "test-pack.linux.sh"
            Target = "test-pack.shared.sh"
        },
        @{
            Name = "test-pack.macos.sh"
            Target = "test-pack.shared.sh"
        }
    )

    foreach ($wrapper in $wrappers) {
        $wrapperPath = Join-Path $repoRoot "scripts/$($wrapper.Name)"
        Assert-True -Condition (Test-Path -LiteralPath $wrapperPath) -Message "$($wrapper.Name) should exist."

        $content = Get-Content -LiteralPath $wrapperPath -Raw
        Assert-True -Condition ($content -match [regex]::Escape($wrapper.Target)) -Message "$($wrapper.Name) should call $($wrapper.Target)."
        Assert-True -Condition ($content -notmatch "pwsh") -Message "$($wrapper.Name) should not require pwsh."
    }
}

Invoke-PackTest "runtime validation fails before CLI execution for missing target repository" {
    $missingPath = Join-Path ([System.IO.Path]::GetTempPath()) "continue-runtime-validation-missing-$([guid]::NewGuid())"
    $result = Invoke-CommandCapture `
        -FilePath (Join-Path $repoRoot "scripts/run-runtime-validation.ps1") `
        -Arguments @("-TargetRepo", $missingPath)

    Assert-True -Condition ($result.ExitCode -ne 0) -Message "Runtime validation should fail for a missing target path."
    Assert-True -Condition ($result.Output -match "Target repository path does not exist") -Message "Missing target error should be reported."
}

Invoke-PackTest "runtime output verifier catches invented filenames and unsupported claims" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "continue-runtime-output-verifier-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $contextPath = Join-Path $tempRoot "runtime-context.md"
        $goodOutputPath = Join-Path $tempRoot "good.md"
        $badOutputPath = Join-Path $tempRoot "bad.md"
        $recommendedOutputPath = Join-Path $tempRoot "recommended.md"

        @"
## Project Files

- BrickLinkBrickSet.csproj
- packages.config
- Properties/ExcelDna.Build.props
"@ | Set-Content -LiteralPath $contextPath

        "Use BrickLinkBrickSet.csproj and packages.config. Compatibility requires current-source verification." |
            Set-Content -LiteralPath $goodOutputPath

        "BrickLinkBrickSet-AddIn.csproj is compatible with .NET Framework 4.8." |
            Set-Content -LiteralPath $badOutputPath

        "recommended new file: CHANGELOG.md should document release history." |
            Set-Content -LiteralPath $recommendedOutputPath

        $good = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/verify-runtime-output.ps1") `
            -Arguments @("-OutputPath", $goodOutputPath, "-ContextPath", $contextPath, "-WorkflowName", "legacy-dotnet-dependency-migration")

        Assert-Equal -Actual $good.ExitCode -Expected 0 -Message "Verifier should pass output that uses context filenames and verification qualifiers."
        Assert-True -Condition ($good.Output -match "PASS runtime output verification") -Message "Verifier pass message should be present."

        $recommended = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/verify-runtime-output.ps1") `
            -Arguments @("-OutputPath", $recommendedOutputPath, "-ContextPath", $contextPath, "-WorkflowName", "documentation")

        Assert-Equal -Actual $recommended.ExitCode -Expected 0 -Message "Verifier should allow recommended-new-file references when clearly labeled."

        $bad = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/verify-runtime-output.ps1") `
            -Arguments @("-OutputPath", $badOutputPath, "-ContextPath", $contextPath, "-WorkflowName", "legacy-dotnet-dependency-migration")

        Assert-True -Condition ($bad.ExitCode -ne 0) -Message "Verifier should fail invented filename output."
        Assert-True -Condition ($bad.Output -match "FILENAME_NOT_IN_CONTEXT") -Message "Verifier should report invented filenames."
        Assert-True -Condition ($bad.Output -match "UNSOURCED_COMPATIBILITY_CLAIM") -Message "Verifier should report unsupported compatibility claims."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "runtime validation runner writes verification outputs" {
    $runnerPath = Join-Path $repoRoot "scripts/run-runtime-validation.ps1"
    $sharedRunnerPath = Join-Path $repoRoot "scripts/run-runtime-validation.shared.sh"

    $runner = Get-Content -LiteralPath $runnerPath -Raw
    $sharedRunner = Get-Content -LiteralPath $sharedRunnerPath -Raw

    Assert-True -Condition ($runner -match "verify-runtime-output\.ps1") -Message "PowerShell runtime runner should call verifier."
    Assert-True -Condition ($runner -match "Local Ollama API preflight failed") -Message "PowerShell runtime runner should fail fast when local Ollama is unreachable."
    Assert-True -Condition ($runner -match "/api/tags") -Message "PowerShell runtime runner should preflight Ollama tags endpoint."
    Assert-True -Condition ($runner -match "Failed guardrail verification") -Message "PowerShell runtime runner should summarize verifier failures."
    Assert-True -Condition ($runner -match "EMPTY_MODEL_OUTPUT") -Message "PowerShell runtime runner should record empty model output instead of crashing."
    Assert-True -Condition ($runner -match "Use only filenames that appear in the supplied runtime repository context") -Message "PowerShell runtime runner should inject filename fidelity guardrails."
    Assert-True -Condition ($runner -match "recommended new file") -Message "PowerShell runtime runner should instruct models how to label absent recommended files."
    Assert-True -Condition ($runner -match "New-FilenameFidelityFallback") -Message "PowerShell runtime runner should create filename-fidelity fallback artifacts."
    Assert-True -Condition ($runner -match "filename-fidelity-fallback\.md") -Message "PowerShell runtime runner should write deterministic fallback files for filename verification failures."
    Assert-True -Condition ($runner -match "FILENAME_NOT_IN_CONTEXT") -Message "PowerShell runtime runner fallback should be tied to filename verifier failures."
    Assert-True -Condition ($sharedRunner -match "verify-runtime-output\.shared\.sh") -Message "Bash runtime runner should call verifier."
    Assert-True -Condition ($sharedRunner -match "Local Ollama API preflight failed") -Message "Bash runtime runner should fail fast when local Ollama is unreachable."
    Assert-True -Condition ($sharedRunner -match "/api/tags") -Message "Bash runtime runner should preflight Ollama tags endpoint."
    Assert-True -Condition ($sharedRunner -match "EMPTY_MODEL_OUTPUT") -Message "Bash runtime runner should record empty model output instead of crashing."
    Assert-True -Condition ($sharedRunner -match "Use only filenames that appear in the supplied runtime repository context") -Message "Bash runtime runner should inject filename fidelity guardrails."
    Assert-True -Condition ($sharedRunner -match "recommended new file") -Message "Bash runtime runner should instruct models how to label absent recommended files."
    Assert-True -Condition ($sharedRunner -match "write_filename_fidelity_fallback") -Message "Bash runtime runner should create filename-fidelity fallback artifacts."
    Assert-True -Condition ($sharedRunner -match "filename-fidelity-fallback\.md") -Message "Bash runtime runner should write deterministic fallback files for filename verification failures."
    Assert-True -Condition ($sharedRunner -match "FILENAME_NOT_IN_CONTEXT") -Message "Bash runtime runner fallback should be tied to filename verifier failures."
    Assert-True -Condition ($sharedRunner -match "\.verification\.txt") -Message "Bash runtime runner should write verification output files."
}

Invoke-PackTest "review prompts include configuration-pack guardrails" {
    $promptNames = @(
        "architecture-review.md",
        "security-review.md",
        "code-review.md",
        "release-readiness.md",
        "refactoring-planner.md"
    )

    foreach ($promptName in $promptNames) {
        $promptPath = Join-Path $repoRoot ".continue/prompts/$promptName"
        $content = Get-Content -LiteralPath $promptPath -Raw

        Assert-True -Condition ($content -match "configuration packs") -Message "$promptName should mention configuration-pack repositories."
        Assert-True -Condition ($content -match "repository type") -Message "$promptName should require repository type classification."
    }
}

Invoke-PackTest "configuration-pack fixture documents bad recommendations" {
    $fixturePath = Join-Path $repoRoot "examples/fixtures/config-pack-review-input.md"
    $content = Get-Content -LiteralPath $fixturePath -Raw

    Assert-True -Condition ($content -match "not an application codebase") -Message "Fixture should define the non-application scenario."
    Assert-True -Condition ($content -match "Known Bad Recommendations") -Message "Fixture should document known bad recommendations."
    Assert-True -Condition ($content -match "@continuedev/cli@1\.5\.47") -Message "Fixture should protect the exact validated Continue CLI fallback."
}

Invoke-PackTest "online model discovery scripts are candidate-only and cross-platform" {
    $scriptNames = @(
        "discover-online-model-candidates.ps1",
        "discover-online-model-candidates.py",
        "discover-online-model-candidates.shared.sh"
    )

    foreach ($scriptName in $scriptNames) {
        $scriptPath = Join-Path $repoRoot "scripts/$scriptName"
        $content = Get-Content -LiteralPath $scriptPath -Raw

        Assert-True -Condition ($content -match "PullsModels") -Message "$scriptName should report that it does not pull models."
        Assert-True -Condition ($content -match "RewritesContinueConfig") -Message "$scriptName should report that it does not rewrite Continue config."
        Assert-True -Condition ($content -notmatch "/api/pull") -Message "$scriptName should not call Ollama pull APIs."
        Assert-True -Condition ($content -notmatch "config\.local\.yaml") -Message "$scriptName should not write local Continue config."
    }

    $wrappers = @(
        @{
            Name = "discover-online-model-candidates.linux.sh"
            Target = "discover-online-model-candidates.shared.sh"
        },
        @{
            Name = "discover-online-model-candidates.macos.sh"
            Target = "discover-online-model-candidates.shared.sh"
        }
    )

    foreach ($wrapper in $wrappers) {
        $wrapperPath = Join-Path $repoRoot "scripts/$($wrapper.Name)"
        Assert-True -Condition (Test-Path -LiteralPath $wrapperPath) -Message "$($wrapper.Name) should exist."

        $content = Get-Content -LiteralPath $wrapperPath -Raw
        Assert-True -Condition ($content -match [regex]::Escape($wrapper.Target)) -Message "$($wrapper.Name) should call the shared discovery script."
        Assert-True -Condition ($content -notmatch "pwsh") -Message "$($wrapper.Name) should not require pwsh."
    }
}

Invoke-PackTest "runtime release discovery is official-source-only and fail closed" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for runtime certification hostile tests."

    $output = @(& $python.Source (Join-Path $repoRoot "scripts/test-runtime-certification-candidates.py") 2>&1)
    Assert-True -Condition ($LASTEXITCODE -eq 0) -Message "Runtime certification hostile tests should pass: $($output -join [Environment]::NewLine)"
    Assert-True -Condition (($output -join "`n") -match "passed 23 checks") -Message "Runtime certification should report its complete hostile-test count."
}

Invoke-PackTest "online model discovery parses a local fixture without network" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "online-model-discovery-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        $fixturePath = Join-Path $tempRoot "model-page.html"
        $outputPath = Join-Path $tempRoot "online-model-candidates.json"

        @"
<html>
  <a href="/library/qwen3.5:9b">qwen3.5:9b</a>
  <a href="/library/devstral-small-2:24b">devstral-small-2:24b</a>
</html>
"@ | Set-Content -LiteralPath $fixturePath

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/discover-online-model-candidates.ps1") `
            -Arguments @("-SourceHtmlPath", $fixturePath, "-Families", "qwen3.5,devstral-small-2", "-OutputPath", $outputPath)

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Discovery script should parse a local fixture."
        Assert-True -Condition (Test-Path -LiteralPath $outputPath) -Message "Discovery script should write a report."

        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        $models = @($report.Candidates | ForEach-Object { $_.Model })

        Assert-True -Condition ($report.RepositoryContentSent -eq $false) -Message "Discovery report should state repository content was not sent."
        Assert-True -Condition ($report.HardwareProfileSent -eq $false) -Message "Discovery report should state hardware profile was not sent."
        Assert-True -Condition ($report.PullsModels -eq $false) -Message "Discovery report should state models were not pulled."
        Assert-True -Condition ($report.RewritesContinueConfig -eq $false) -Message "Discovery report should state Continue config was not rewritten."
        Assert-True -Condition ($report.WritesCertificationInventory -eq $false) -Message "Candidate updates must not rewrite the certification inventory."
        Assert-True -Condition ($report.StartsTests -eq $false) -Message "Candidate updates must not start tests."
        Assert-True -Condition ($report.ChangesAutomaticModelSelection -eq $false) -Message "Candidate updates must not change automatic model selection."
        Assert-True -Condition ($null -ne $report.UpdateSummary) -Message "Discovery should include an inventory update summary."
        Assert-True -Condition (Test-Path -LiteralPath ([System.IO.Path]::ChangeExtension($outputPath, ".md"))) -Message "Discovery should write a human-readable review queue."
        Assert-True -Condition ($models -contains "qwen3.5:9b") -Message "Discovery report should include qwen3.5 fixture candidate."
        Assert-True -Condition ($models -contains "devstral-small-2:24b") -Message "Discovery report should include devstral fixture candidate."
        $doc = Get-Content -LiteralPath (Join-Path $repoRoot "docs/online-model-discovery.md") -Raw
        Assert-True -Condition ($doc -match "VRAM-Aware Candidate Annotation") -Message "Online discovery docs should explain local VRAM annotation."
        Assert-True -Condition ($doc -match "queried source") -Message "Online discovery docs should explain source-neutral discovery output."
        Assert-True -Condition ($doc -match "HardwareProfileSent") -Message "Online discovery docs should state hardware profiles are not sent online."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "online model discovery normalizes Ollama and Hugging Face fixtures" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "multi-source-model-discovery-$([guid]::NewGuid())"
    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        $outputPath = Join-Path $tempRoot "candidates.json"
        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/discover-online-model-candidates.ps1") `
            -Arguments @(
                "-Sources", "ollama,huggingface",
                "-Families", "qwen3.5",
                "-SourceHtmlPath", (Join-Path $repoRoot "examples/fixtures/ollama-model-library.html"),
                "-HuggingFaceJsonPath", (Join-Path $repoRoot "examples/fixtures/huggingface-model-search-response.json"),
                "-OutputPath", $outputPath
            )
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Multi-source fixture discovery should pass."
        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        $contract = Get-Content -LiteralPath (Join-Path $repoRoot "config/model-discovery-contract.json") -Raw | ConvertFrom-Json
        $sources = Get-Content -LiteralPath (Join-Path $repoRoot "config/model-discovery-sources.json") -Raw | ConvertFrom-Json
        Assert-Equal -Actual $report.SchemaVersion -Expected 2 -Message "Discovery report should use normalized schema v2."
        Assert-True -Condition (@($report.Sources) -contains "ollama" -and @($report.Sources) -contains "huggingface") -Message "Report should identify both source adapters."
        Assert-True -Condition (@($sources.defaultSources) -contains "ollama" -and @($sources.defaultSources) -contains "ollama-newest" -and @($sources.defaultSources) -contains "official-publishers" -and @($sources.defaultSources) -contains "huggingface") -Message "Source catalog should enable seeded, newest-index, official-publisher, and general Hub discovery."
        Assert-True -Condition (@($contract.candidateRequiredFields) -contains "Revision" -and @($contract.candidateRequiredFields) -contains "License" -and @($contract.candidateRequiredFields) -contains "QuantizationSignals") -Message "Contract should require provenance, licensing, and quantization metadata."
        Assert-True -Condition ($contract.rules.publisherLookbackCannotBeNarrowedByManualOverride -eq $true -and $contract.rules.newRegistryFamiliesAreDiscoveredWithoutSeedQueries -eq $true) -Message "Discovery must protect the publisher lookback floor and discover unfamiliar registry families."
        $hub = @($report.Candidates | Where-Object { $_.SourceId -eq "huggingface" })
        Assert-Equal -Actual $hub.Count -Expected 2 -Message "Hugging Face fixture candidates should be normalized and deduplicated."
        $gguf = @($hub | Where-Object { $_.Formats -contains "gguf" }) | Select-Object -First 1
        $gated = @($hub | Where-Object { $_.Gated -eq "manual" }) | Select-Object -First 1
        Assert-True -Condition ($null -ne $gguf -and $gguf.RuntimeCandidates -contains "ollama-import" -and $gguf.DirectOllamaPull -eq $false) -Message "Hub GGUF should be an import candidate, not a direct Ollama pull."
        Assert-True -Condition ($null -ne $gated -and $gated.ValidationStatus -eq "candidate-only") -Message "Gated Hub models should remain candidate-only."
        Assert-True -Condition (@($report.Candidates | Where-Object { $_.ValidationStatus -ne "candidate-only" }).Count -eq 0) -Message "Discovery must never promote candidates."
        Assert-True -Condition ($report.PullsModels -eq $false -and $report.RewritesContinueConfig -eq $false) -Message "Multi-source discovery must remain read-only."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "model catalog assembly is license hardware evidence and input safe" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "model-catalog-test-$([guid]::NewGuid())"
    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        $discoveryPath = Join-Path $tempRoot "discovery.json"
        $catalogPath = Join-Path $tempRoot "catalog.json"
        $maliciousPath = Join-Path $tempRoot "malicious.json"
        $maliciousOutput = Join-Path $tempRoot "malicious-output.json"

        $discovery = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/discover-online-model-candidates.ps1") `
            -Arguments @(
                "-Sources", "huggingface",
                "-Families", "tool calling",
                "-HuggingFaceJsonPath", (Join-Path $repoRoot "examples/fixtures/huggingface-model-search-response.json"),
                "-AvailableVramGb", "64",
                "-OutputPath", $discoveryPath
            )
        Assert-Equal -Actual $discovery.ExitCode -Expected 0 -Message "Offline discovery fixture should succeed."

        $fixture = Get-Content -LiteralPath $discoveryPath -Raw | ConvertFrom-Json
        $fixture.Candidates[0].Model = "qwen3.5:9b"
        $fixture.Candidates[0].ArtifactId = "qwen3.5:9b"
        $fixture | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $discoveryPath -Encoding utf8

        $build = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/build-model-catalog.ps1") `
            -Arguments @("-DiscoveryReportPath", $discoveryPath, "-OutputPath", $catalogPath)
        Assert-Equal -Actual $build.ExitCode -Expected 0 -Message "Catalog assembly should succeed."
        $catalog = Get-Content -LiteralPath $catalogPath -Raw | ConvertFrom-Json
        $recommended = @($catalog.entries | Where-Object { $_.displayName -eq "qwen3.5:9b" }) | Select-Object -First 1
        $gated = @($catalog.entries | Where-Object { $_.displayName -eq "example-security/antares-fixture" }) | Select-Object -First 1

        Assert-Equal -Actual $catalog.schemaVersion -Expected 1 -Message "Catalog should use contract v1."
        Assert-Equal -Actual $catalog.summary.entryCount -Expected 2 -Message "Catalog should retain both exact candidates."
        Assert-True -Condition ($recommended.beginner.recommendedForThisComputer -eq $false) -Message "Model-tag evidence must not promote a newly discovered revision."
        Assert-True -Condition ($recommended.readiness.records.Count -gt 0 -and $recommended.readiness.exactArtifactRevisionBound -eq $false) -Message "Existing model-tag evidence should remain visible but revision-unbound."
        Assert-True -Condition ($recommended.security.blockers -contains "evidence-revision-unbound") -Message "Revision-unbound evidence should be an explicit blocker."
        Assert-True -Condition ($recommended.hardwareFit.label -eq "excellent") -Message "64 GB should include fitting headroom for the 33B fixture estimate."
        Assert-True -Condition ($gated.state -eq "blocked" -and $gated.security.blockers -contains "artifact-access-gated") -Message "Gated candidates should remain blocked."
        Assert-True -Condition ($catalog.effects.pullsModels -eq $false -and $catalog.effects.executesRemoteCode -eq $false) -Message "Catalog assembly must have no model or remote-code effects."

        $overwrite = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/build-model-catalog.ps1") `
            -Arguments @("-DiscoveryReportPath", $discoveryPath, "-OutputPath", $catalogPath)
        Assert-True -Condition ($overwrite.ExitCode -ne 0 -and $overwrite.Output -match "MODEL_CATALOG_REJECTED") -Message "Catalog output should be exclusive and refuse overwrite."

        $hostile = Get-Content -LiteralPath $discoveryPath -Raw | ConvertFrom-Json
        $hostile.Candidates[0].ArtifactId = "../escape"
        $hostile.Candidates[0].License = "CC-BY-NC-4.0"
        $hostile | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $maliciousPath -Encoding utf8
        $rejected = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/build-model-catalog.ps1") `
            -Arguments @("-DiscoveryReportPath", $maliciousPath, "-OutputPath", $maliciousOutput)
        Assert-True -Condition ($rejected.ExitCode -ne 0 -and $rejected.Output -match "MODEL_CATALOG_REJECTED") -Message "Unsafe artifact identifiers should be rejected."
        Assert-True -Condition (-not (Test-Path -LiteralPath $maliciousOutput)) -Message "Rejected input must not create output."

        $contract = Get-Content -LiteralPath (Join-Path $repoRoot "config/model-catalog-contract.json") -Raw | ConvertFrom-Json
        $doc = Get-Content -LiteralPath (Join-Path $repoRoot "docs/model-catalog.md") -Raw
        $workflows = Get-Content -LiteralPath (Join-Path $repoRoot "config/workflows.json") -Raw | ConvertFrom-Json
        Assert-True -Condition ($contract.rules.missingLicenseBlocksAutomaticPromotion -eq $true -and $contract.rules.executesRemoteCode -eq $false) -Message "Contract should fail closed on license and remote code."
        Assert-True -Condition ($doc -match "Two Product Views, One Policy Decision" -and $doc -match "Advanced controls cannot bypass") -Message "Catalog docs should define beginner and advanced views over one policy."
        Assert-True -Condition ($doc -match "Moonshot AI's Kimi family is documentation-only and untested" -and $doc -match "not active catalog entries" -and $doc -match "automatic downloads" -and $doc -match "installer options" -and $doc -match "supported providers" -and $doc -match "Community results remain experimental") -Message "Untested Kimi models must remain documentation-only and unable to bypass exact-profile promotion gates."
        Assert-True -Condition (@($workflows.workflows | Where-Object { $_.id -eq "build-model-catalog" }).Count -eq 1) -Message "Workflow registry should expose catalog assembly."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "online model discovery supports local VRAM annotation without leaking profiles" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "online-model-discovery-vram-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        $fixturePath = Join-Path $tempRoot "model-page.html"
        $profilePath = Join-Path $tempRoot "model-profile.json"
        $outputPath = Join-Path $tempRoot "online-model-candidates.json"

        @"
<html>
  <a href="/library/qwen3.5:9b">qwen3.5:9b</a>
  <a href="/library/qwen3.5:35b">qwen3.5:35b</a>
  <a href="/library/qwen3.5:9b-mlx">qwen3.5:9b-mlx</a>
  <a href="/library/qwen3.5:cloud">qwen3.5:cloud</a>
</html>
"@ | Set-Content -LiteralPath $fixturePath

        @"
{
  "Platform": "Windows",
  "Gpus": [
    {"Name":"fixture-gpu","VramGb":16,"MemoryType":"dedicated"}
  ]
}
"@ | Set-Content -LiteralPath $profilePath

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/discover-online-model-candidates.ps1") `
            -Arguments @("-SourceHtmlPath", $fixturePath, "-Families", "qwen3.5", "-ModelProfilePath", $profilePath, "-VramSelectionMode", "TotalDedicated", "-OutputPath", $outputPath)

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Discovery script should parse a fixture with local VRAM annotation."
        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        $small = @($report.Candidates | Where-Object { $_.Model -eq "qwen3.5:9b" }) | Select-Object -First 1
        $large = @($report.Candidates | Where-Object { $_.Model -eq "qwen3.5:35b" }) | Select-Object -First 1
        $cloud = @($report.SkippedCandidates | Where-Object { $_.Model -eq "qwen3.5:cloud" }) | Select-Object -First 1
        $mlx = @($report.SkippedCandidates | Where-Object { $_.Model -eq "qwen3.5:9b-mlx" }) | Select-Object -First 1
        $candidateModels = @($report.Candidates | ForEach-Object { $_.Model })

        Assert-True -Condition ($report.HardwareProfileSent -eq $false) -Message "Discovery report should state hardware profile was not sent."
        Assert-True -Condition ($report.ModelProfilePath -eq "redacted") -Message "Discovery report should redact model profile path."
        Assert-True -Condition ($report.AvailableVramGb -eq 16) -Message "Discovery report should record local VRAM estimate."
        Assert-True -Condition ($report.ModelHostPlatform -eq "Windows") -Message "Discovery report should record the model host platform."
        Assert-True -Condition ($small.VramRecommendation.FitsAvailableVram -eq $true) -Message "Small fixture model should fit the local VRAM estimate."
        Assert-True -Condition ($large.VramRecommendation.FitsAvailableVram -eq $false) -Message "Large fixture model should exceed the local VRAM estimate."
        Assert-True -Condition ($large.Status -eq "online candidate above vram estimate") -Message "Oversized fixture model should be marked above VRAM estimate."
        Assert-True -Condition ($null -ne $cloud) -Message "Cloud fixture model should be skipped, not treated as pullable."
        Assert-True -Condition ($null -ne $mlx) -Message "MLX fixture model should be skipped on non-macOS model hosts."
        Assert-True -Condition ($candidateModels -notcontains "qwen3.5:cloud") -Message "Cloud fixture model should not be included in pullable candidates."
        Assert-True -Condition ($candidateModels -notcontains "qwen3.5:9b-mlx") -Message "MLX fixture model should not be included in pullable candidates for Windows model host."
        Assert-True -Condition ($cloud.FailureSignal -eq "MODEL_SKIPPED_FOR_PLATFORM") -Message "Cloud fixture model should record a platform skip signal."
        Assert-True -Condition ($mlx.FailureSignal -eq "MODEL_SKIPPED_FOR_PLATFORM") -Message "MLX fixture model should record a platform skip signal."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "remote hardware profile scripts are documented and SSH-based" {
    $psScriptPath = Join-Path $repoRoot "scripts/get-remote-model-profile.ps1"
    $sharedScriptPath = Join-Path $repoRoot "scripts/get-remote-model-profile.shared.sh"
    $docPath = Join-Path $repoRoot "docs/remote-hardware-profile.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $selectionPath = Join-Path $repoRoot "docs/local-model-selection.md"

    Assert-True -Condition (Test-Path -LiteralPath $psScriptPath) -Message "Windows remote profile script should exist."
    Assert-True -Condition (Test-Path -LiteralPath $sharedScriptPath) -Message "Shared remote profile script should exist."
    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Remote hardware profile docs should exist."

    $psScript = Get-Content -LiteralPath $psScriptPath -Raw
    $sharedScript = Get-Content -LiteralPath $sharedScriptPath -Raw
    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $selection = Get-Content -LiteralPath $selectionPath -Raw

    Assert-True -Condition ($psScript -match "RemoteHost") -Message "Windows remote profile script should require a remote host."
    Assert-True -Condition ($psScript -match "get-local-model-profile\.linux\.sh") -Message "Windows remote profile script should reuse the Linux profile helper."
    Assert-True -Condition ($psScript -match "get-local-model-profile\.macos\.sh") -Message "Windows remote profile script should support macOS remote hosts."
    Assert-True -Condition ($psScript -match "ssh") -Message "Windows remote profile script should use SSH."
    Assert-True -Condition ($psScript -match "BatchMode=yes") -Message "Windows remote profile script should default to non-interactive SSH."
    Assert-True -Condition ($psScript -match "TimeoutSeconds") -Message "Windows remote profile script should expose a timeout."
    Assert-True -Condition ($psScript -match "SSH closed before the profile script could be sent") -Message "Windows remote profile script should report early SSH exits clearly."
    Assert-True -Condition ($psScript -match "scp") -Message "Windows remote profile script should use scp for interactive SSH mode."
    Assert-True -Condition ($psScript -match "local-engineering-agent-profile") -Message "Windows remote profile script should use a temporary remote profiler path."
    Assert-True -Condition ($psScript -match "\[1/6\] Checking local SSH tools") -Message "PowerShell remote profile script should show the first progress step."
    Assert-True -Condition ($psScript -match "\[6/6\] Validating remote profile JSON") -Message "PowerShell remote profile script should show the JSON validation progress step."
    Assert-True -Condition ($sharedScript -match "--remote-host") -Message "Shared remote profile script should expose remote-host."
    Assert-True -Condition ($sharedScript -match "BatchMode=yes") -Message "Shared remote profile script should default to non-interactive SSH."
    Assert-True -Condition ($sharedScript -match "--timeout-seconds") -Message "Shared remote profile script should expose a timeout."
    Assert-True -Condition ($sharedScript -match "scp") -Message "Shared remote profile script should use scp for interactive SSH mode."
    Assert-True -Condition ($sharedScript -match "local-engineering-agent-profile") -Message "Shared remote profile script should use a temporary remote profiler path."
    Assert-True -Condition ($sharedScript -match "\[1/6\] Checking local SSH tools") -Message "Shared remote profile script should show the first progress step."
    Assert-True -Condition ($sharedScript -match "\[6/6\] Validating remote profile JSON") -Message "Shared remote profile script should show the JSON validation progress step."
    Assert-True -Condition ($sharedScript -match "bash -s -- --json") -Message "Shared remote profile script should run the local profile script remotely as JSON."
    Assert-True -Condition ($sharedScript -match "get-local-model-profile\.linux\.sh") -Message "Shared remote profile script should reuse the Linux profile helper."
    Assert-True -Condition ($sharedScript -match "get-local-model-profile\.macos\.sh") -Message "Shared remote profile script should support macOS remote hosts."
    Assert-True -Condition ($doc -match "Windows laptop to Linux Ollama server") -Message "Remote hardware profile docs should cover Windows-to-Linux."
    Assert-True -Condition ($doc -match "ModelProfilePath") -Message "Remote hardware profile docs should show model test integration."
    Assert-True -Condition ($doc -match "does not install files on the remote machine") -Message "Remote hardware profile docs should describe the no-install remote behavior."
    Assert-True -Condition ($doc -match "SSH Preflight") -Message "Remote hardware profile docs should include SSH preflight guidance."
    Assert-True -Condition ($doc -match "TimeoutSeconds") -Message "Remote hardware profile docs should document timeout behavior."
    Assert-True -Condition ($doc -match "SSH pipe was closed") -Message "Remote hardware profile docs should cover early SSH pipe closure."
    Assert-True -Condition ($doc -match "copy-and-run") -Message "Remote hardware profile docs should explain interactive copy-and-run mode."
    Assert-True -Condition ($doc -match "scp") -Message "Remote hardware profile docs should mention scp for interactive mode."
    Assert-True -Condition ($doc -match "Progress Output") -Message "Remote hardware profile docs should explain numbered progress output."
    Assert-True -Condition ($doc -match "\[5/6\]") -Message "Remote hardware profile docs should explain the remote detection progress step."
    Assert-True -Condition ($engineeringIndex -match "docs/remote-hardware-profile.md") -Message "Engineering index should link to remote hardware profile docs."
    Assert-True -Condition ($selection -match "remote-hardware-profile.md") -Message "Local model selection docs should link to remote hardware profile docs."
}
Invoke-PackTest "local agent model tests support explicit failed-model cleanup" {
    $psScriptPath = Join-Path $repoRoot "scripts/test-local-agent-models.ps1"
    $bashScriptPath = Join-Path $repoRoot "scripts/test-local-agent-models.shared.sh"
    $docPath = Join-Path $repoRoot "docs/local-agent-model-testing.md"

    $psScript = Get-Content -LiteralPath $psScriptPath -Raw
    $bashScript = Get-Content -LiteralPath $bashScriptPath -Raw
    $doc = Get-Content -LiteralPath $docPath -Raw

    Assert-True -Condition ($psScript -match "RemoveFailedModels") -Message "PowerShell model test script should expose RemoveFailedModels."
    Assert-True -Condition ($psScript -match "\[1/8\] Preparing local Agent model test run") -Message "PowerShell model test script should print numbered progress output."
    Assert-True -Condition ($psScript -match "\[8/8\] Writing sanitized report") -Message "PowerShell model test script should print report-writing progress output."
    Assert-True -Condition ($psScript -match "Large model pulls may need 1800 seconds") -Message "PowerShell model test script should explain large model pull timeouts."
    Assert-True -Condition ($psScript -match "/api/delete") -Message "PowerShell model test script should use Ollama delete API for cleanup."
    Assert-True -Condition ($psScript -match "Removal") -Message "PowerShell model test script should report per-model removal details."
    Assert-True -Condition ($bashScript -match "--remove-failed-models") -Message "Bash model test script should expose remove-failed-models."
    Assert-True -Condition ($bashScript -match "\[1/8\] Preparing local Agent model test run") -Message "Bash model test script should print numbered progress output."
    Assert-True -Condition ($bashScript -match "--timeout-seconds") -Message "Bash model test script should expose timeout-seconds."
    Assert-True -Condition ($bashScript -match "Large model pulls may need") -Message "Bash model test script should explain large model pull timeouts."
    Assert-True -Condition ($bashScript -match 'method="DELETE"') -Message "Bash model test script should use Ollama delete API for cleanup."
    Assert-True -Condition ($bashScript -match "Removal") -Message "Bash model test script should report per-model removal details."
    Assert-True -Condition ($doc -match "Remove Failed Models") -Message "Docs should explain failed-model cleanup."
    Assert-True -Condition ($doc -match "Progress Output And Pull Timeouts") -Message "Docs should explain model-test progress output."
    Assert-True -Condition ($doc -match "TimeoutSeconds 1800") -Message "Docs should show a longer timeout for large model pulls."
    Assert-True -Condition ($doc -match "--timeout-seconds 1800") -Message "Docs should show the Bash timeout flag for large model pulls."
    Assert-True -Condition ($doc -match "destructive") -Message "Docs should warn that failed-model cleanup is destructive."
    Assert-True -Condition ($doc -match "RemoveFailedModels") -Message "Docs should include the PowerShell cleanup flag."
    Assert-True -Condition ($doc -match "--remove-failed-models") -Message "Docs should include the Bash cleanup flag."
    Assert-True -Condition ($psScript -match "AvailableVramGb") -Message "PowerShell model test script should expose AvailableVramGb."
    Assert-True -Condition ($psScript -match "MODEL_SKIPPED_FOR_VRAM") -Message "PowerShell model test script should skip oversized models before pull."
    Assert-True -Condition ($psScript -match "IncludeOversizedModels") -Message "PowerShell model test script should allow explicit oversized testing override."
    Assert-True -Condition ($bashScript -match "--available-vram-gb") -Message "Bash model test script should expose available-vram-gb."
    Assert-True -Condition ($bashScript -match "MODEL_SKIPPED_FOR_VRAM") -Message "Bash model test script should skip oversized models before pull."
    Assert-True -Condition ($bashScript -match "--include-oversized-models") -Message "Bash model test script should allow explicit oversized testing override."
    Assert-True -Condition ($psScript -match "MODEL_SKIPPED_FOR_PLATFORM") -Message "PowerShell model test script should skip platform-incompatible models before pull."
    Assert-True -Condition ($psScript -match 'Where-Object \{ \$null -ne \$_ \}') -Message "PowerShell model test script should not treat an empty Ollama ps response as a resident model."
    Assert-True -Condition ($bashScript -match "MODEL_SKIPPED_FOR_PLATFORM") -Message "Bash model test script should skip platform-incompatible models before pull."
    Assert-True -Condition ($psScript -match "Get-TestRecommendation") -Message "PowerShell model test script should produce a recommendation object."
    Assert-True -Condition ($bashScript -match "test_recommendation") -Message "Bash model test script should produce a recommendation object."
    Assert-True -Condition ($psScript -match "Recommended model:") -Message "PowerShell model test script should print a recommended model."
    Assert-True -Condition ($bashScript -match "Recommended model:") -Message "Bash model test script should print a recommended model."
    Assert-True -Condition ($doc -match "Recommendation Output") -Message "Docs should explain recommendation output."
    Assert-True -Condition ($doc -match "Recommended model:") -Message "Docs should mention the recommended model terminal output."
    Assert-True -Condition ($doc -match "Recommendation") -Message "Docs should mention the JSON recommendation object."
    Assert-True -Condition ($doc -match "Platform-Specific Pull Safety") -Message "Docs should explain platform-specific pull safety."
    Assert-True -Condition ($doc -match "MODEL_SKIPPED_FOR_PLATFORM") -Message "Docs should include the platform skip signal."
    Assert-True -Condition ($doc -match "MLX") -Message "Docs should mention MLX platform handling."
    Assert-True -Condition ($doc -match "cloud") -Message "Docs should mention cloud tag handling."
    Assert-True -Condition ($doc -match "Gate Pulls By Available VRAM") -Message "Docs should explain VRAM-gated pulls."
    Assert-True -Condition ($doc -match "AvailableVramGb") -Message "Docs should include the PowerShell VRAM flag."
    Assert-True -Condition ($doc -match "--available-vram-gb") -Message "Docs should include the Bash VRAM flag."
    Assert-True -Condition ($psScript -match "ModelProfilePath") -Message "PowerShell model test script should accept a model profile path."
    Assert-True -Condition ($psScript -match "VramSelectionMode") -Message "PowerShell model test script should expose VRAM selection mode."
    Assert-True -Condition ($psScript -match "Get-AvailableVramFromProfile") -Message "PowerShell model test script should derive VRAM from profile JSON."
    Assert-True -Condition ($bashScript -match "--model-profile-path") -Message "Bash model test script should accept a model profile path."
    Assert-True -Condition ($bashScript -match "--vram-selection-mode") -Message "Bash model test script should expose VRAM selection mode."
    Assert-True -Condition ($bashScript -match "available_vram_from_profile") -Message "Bash model test script should derive VRAM from profile JSON."
    Assert-True -Condition ($doc -match "get-local-model-profile") -Message "Docs should connect VRAM gating to the local model profile scripts."
    Assert-True -Condition ($doc -match "ModelProfilePath") -Message "Docs should include the PowerShell profile path flag."
    Assert-True -Condition ($doc -match "--model-profile-path") -Message "Docs should include the Bash profile path flag."
    Assert-True -Condition ($doc -match "VramSelectionMode") -Message "Docs should explain the VRAM selection mode."
}
Invoke-PackTest "hardware-aware recommendation scripts emit sanitized model lanes" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "hardware-recommendation-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        $profilePath = Join-Path $tempRoot "model-profile.json"
        $outputPath = Join-Path $tempRoot "recommendation.json"

        @"
{
  "Platform": "Windows",
  "CpuArchitecture": "x64",
  "SystemRamGb": 32,
  "Gpus": [
    {"Name":"fixture gpu","VramGb":16,"MemoryType":"dedicated"}
  ],
  "OllamaModels": ["qwen3.5:9b", "qwen3-coder:30b"]
}
"@ | Set-Content -LiteralPath $profilePath

        $result = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/recommend-local-agent-config.ps1") `
            -Arguments @("-ModelProfilePath", $profilePath, "-OutputPath", $outputPath, "-VramSelectionMode", "MaxDedicated")

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Recommendation script should run against a sanitized fixture."
        Assert-True -Condition (Test-Path -LiteralPath $outputPath) -Message "Recommendation script should write a report."

        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        $script = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/recommend-local-agent-config.ps1") -Raw
        $sharedScript = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/recommend-local-agent-config.shared.sh") -Raw
        $doc = Get-Content -LiteralPath (Join-Path $repoRoot "docs/hardware-aware-recommendations.md") -Raw
        $readme = Get-Content -LiteralPath (Join-Path $repoRoot "README.md") -Raw

        Assert-True -Condition ($report.Recommendation.Status -eq "recommended") -Message "Recommendation should select an approved-write model from evidence."
        Assert-True -Condition ($report.Recommendation.WriteSafeModel -eq "qwen3.5:9b") -Message "WRITE SAFE should choose the approved-write ready model."
        Assert-True -Condition ($report.ModelLanes.Contract -eq "surface-neutral") -Message "Recommendation should emit a surface-neutral model lane contract."
        Assert-True -Condition ($report.ModelLanes.WriteSafe.ToolUse -eq "approved-write") -Message "WRITE SAFE lane should describe approved-write tool use."
        Assert-True -Condition ($report.ModelLanes.WriteSafe.RecommendedRoles -contains "edit") -Message "Surface-neutral WRITE SAFE lane should include edit role guidance."
        Assert-True -Condition ($report.ContinueProfiles.WriteSafe.Roles -contains "edit") -Message "WRITE SAFE should include edit role guidance."
        Assert-True -Condition ($report.ContinueProfiles.PlanOnly.Roles -notcontains "edit") -Message "PLAN ONLY should not include edit role guidance."
        Assert-True -Condition ($report.ModelProfilePath -eq "redacted") -Message "Recommendation output should redact model profile path."
        Assert-True -Condition ($report.Privacy.RepositoryContentSent -eq $false) -Message "Recommendation output should state repository content was not sent."
        Assert-True -Condition ($report.Privacy.HardwareProfileSentOnline -eq $false) -Message "Recommendation output should state hardware profile was not sent online."
        Assert-True -Condition (($report | ConvertTo-Json -Depth 20) -notmatch "Users|OneDrive|192\.168\.|localhost") -Message "Recommendation output should not leak local paths or endpoints."
        Assert-True -Condition ($script -match "VramSelectionMode") -Message "PowerShell recommendation script should support VRAM selection mode."
        Assert-True -Condition ($script -match "config/evidence-catalog.tsv") -Message "PowerShell recommendation script should use evidence catalog by default."
        Assert-True -Condition ($sharedScript -match "python3 is required") -Message "Bash recommendation script should clearly state its python3 requirement."
        Assert-True -Condition ($sharedScript -match '"ModelLanes"') -Message "Bash recommendation script should emit surface-neutral model lanes."
        Assert-True -Condition ($sharedScript -match "HardwareProfileSentOnline") -Message "Bash recommendation script should emit sanitized privacy fields."
        Assert-True -Condition ($doc -match "ModelLanes") -Message "Recommendation docs should explain surface-neutral model lanes."
        Assert-True -Condition ($doc -match "WRITE SAFE") -Message "Recommendation docs should explain WRITE SAFE lane."
        Assert-True -Condition ($doc -match "does not read repository source code") -Message "Recommendation docs should explain privacy boundaries."
        Assert-True -Condition ($engineeringIndex -match "docs/hardware-aware-recommendations.md") -Message "Engineering index should link the hardware-aware recommendation path."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "capability evidence v2 blocks cross-surface inheritance and aggregates conservatively" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "evidence-v2-recommendation-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        $profilePath = Join-Path $tempRoot "model-profile.json"
        $catalogPath = Join-Path $tempRoot "evidence.tsv"
        $outputPath = Join-Path $tempRoot "recommendation.json"

        @"
{
  "Platform": "Windows",
  "CpuArchitecture": "x64",
  "SystemRamGb": 32,
  "Gpus": [{"Name":"fixture gpu","VramGb":16,"MemoryType":"dedicated"}],
  "OllamaModels": ["qwen3.5:9b", "fixture-tool:1b"]
}
"@ | Set-Content -LiteralPath $profilePath

        @"
schema_version	area	subject	surface	surface_version	provider	os	model	operation	validation_mode	status	evidence	notes
2	model-tool-use	passing write	Continue Agent	not-recorded	Ollama	Windows	qwen3.5:9b	scoped-write	editor-agent	approved-write-ready	examples/model-tool-use-validation.md	Passing record.
2	model-tool-use	conflicting write	Continue Agent	not-recorded	Ollama	Windows	qwen3.5:9b	scoped-write	editor-agent	partial-pass	examples/model-tool-use-validation.md	Conservative duplicate.
2	model-tool-use	other surface write	OtherAgent	not-recorded	Ollama	Windows	qwen3.5:9b	scoped-write	editor-agent	approved-write-ready	examples/editor-surface-validation.md	Must not be inherited.
2	model-tool-use	exact write only	Continue Agent	not-recorded	Ollama	Windows	fixture-tool:1b	scoped-write	editor-agent	approved-write-ready	examples/model-tool-use-validation.md	Must not imply plan readiness.
"@ | Set-Content -LiteralPath $catalogPath

        $result = Invoke-CommandCapture -FilePath (Join-Path $repoRoot "scripts/recommend-local-agent-config.ps1") -Arguments @("-ModelProfilePath", $profilePath, "-EvidenceCatalogPath", $catalogPath, "-OutputPath", $outputPath)

        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Recommendation should process v2 duplicate evidence."
        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        $candidate = @($report.Candidates | Where-Object { $_.Model -eq "qwen3.5:9b" })[0]
        Assert-Equal -Actual $report.EvidenceContractVersion -Expected 2 -Message "Recommendation should report evidence contract v2."
        Assert-Equal -Actual $report.EvidenceTarget.Surface -Expected "Continue Agent" -Message "Recommendation should report the exact target surface."
        Assert-Equal -Actual $candidate.OperationEvidence.ScopedWrite.Status -Expected "partial-pass" -Message "Duplicate evidence should aggregate to the most conservative status."
        Assert-Equal -Actual $candidate.OperationEvidence.ScopedWrite.RecordCount -Expected 2 -Message "Aggregation should retain duplicate record count."
        Assert-Equal -Actual $candidate.OperationEvidence.ScopedWrite.Evidence.Count -Expected 1 -Message "Aggregation should retain unique provenance paths."
        Assert-Equal -Actual $report.Recommendation.WriteSafeModel -Expected "fixture-tool:1b" -Message "Exact write evidence should remain eligible."
        Assert-True -Condition ($null -eq $report.Recommendation.PlanOnlyModel) -Message "Write evidence should not be inherited by the plan operation."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "lane-specific scoring keeps write conservative and prefers fitting capacity for plan and review" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "lane-scoring-test-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        $profilePath = Join-Path $tempRoot "model-profile.json"
        $catalogPath = Join-Path $tempRoot "evidence.tsv"
        $outputPath = Join-Path $tempRoot "recommendation.json"

        @"
{
  "Platform": "Windows",
  "CpuArchitecture": "x64",
  "SystemRamGb": 128,
  "Gpus": [{"Name":"fixture gpu","VramGb":64,"MemoryType":"dedicated"}],
  "OllamaModels": ["qwen3.5:9b", "qwen3-coder:30b"]
}
"@ | Set-Content -LiteralPath $profilePath

        @"
schema_version	area	subject	surface	surface_version	provider	os	model	operation	validation_mode	status	evidence	notes
2	model-tool-use	small write	Continue Agent	not-recorded	Ollama	Windows	qwen3.5:9b	scoped-write	editor-agent	approved-write-ready	examples/model-tool-use-validation.md	Small validated writer.
2	model-tool-use	small plan	Continue Agent	not-recorded	Ollama	Windows	qwen3.5:9b	plan	editor-agent	plan-validated	examples/model-tool-use-validation.md	Small validated planner.
2	model-tool-use	small review	Continue Agent	not-recorded	Ollama	Windows	qwen3.5:9b	review	editor-agent	review-validated	examples/model-tool-use-validation.md	Small validated reviewer.
2	model-tool-use	large plan	Continue Agent	not-recorded	Ollama	Windows	qwen3-coder:30b	plan	editor-agent	plan-validated	examples/model-tool-use-validation.md	Large validated planner.
2	model-tool-use	large review	Continue Agent	not-recorded	Ollama	Windows	qwen3-coder:30b	review	editor-agent	review-validated	examples/model-tool-use-validation.md	Large validated reviewer.
"@ | Set-Content -LiteralPath $catalogPath

        $result = Invoke-CommandCapture -FilePath (Join-Path $repoRoot "scripts/recommend-local-agent-config.ps1") -Arguments @("-ModelProfilePath", $profilePath, "-EvidenceCatalogPath", $catalogPath, "-OutputPath", $outputPath, "-ContextTargetTokens", "32768", "-MemoryReserveGb", "6")
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Lane-specific recommendation should succeed."

        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        Assert-Equal -Actual $report.SelectionPolicy.Version -Expected 1 -Message "Recommendation should identify lane scoring policy version 1."
        Assert-Equal -Actual $report.FitPolicy.Version -Expected 1 -Message "Recommendation should identify fit policy version 1."
        Assert-Equal -Actual $report.FitPolicy.ContextTargetTokens -Expected 32768 -Message "Recommendation should preserve the requested context target."
        Assert-Equal -Actual $report.Recommendation.WriteSafeModel -Expected "qwen3.5:9b" -Message "WRITE SAFE should keep the exact approved writer with greater headroom."
        Assert-Equal -Actual $report.Recommendation.PlanOnlyModel -Expected "qwen3-coder:30b" -Message "PLAN ONLY should prefer the larger fitting model with exact plan evidence."
        Assert-Equal -Actual $report.Recommendation.DeepReviewModel -Expected "qwen3-coder:30b" -Message "DEEP REVIEW should prefer the larger fitting model with exact review evidence."

        $small = @($report.Candidates | Where-Object { $_.Model -eq "qwen3.5:9b" })[0]
        $large = @($report.Candidates | Where-Object { $_.Model -eq "qwen3-coder:30b" })[0]
        Assert-True -Condition $small.LaneScores.WriteSafe.Eligible -Message "Small model should expose eligible WRITE SAFE scoring."
        Assert-Equal -Actual $small.ModelFit.Source -Expected "model-fit-catalog" -Message "Known models should use explicit fit metadata."
        Assert-Equal -Actual $small.ModelFit.MemoryReserveGb -Expected 6 -Message "Explicit memory reserve should override the catalog reserve."
        Assert-Equal -Actual $small.RecommendedMinVramGb -Expected 16.5 -Message "Context and reserve should affect the fit estimate."
        Assert-True -Condition (-not $large.LaneScores.WriteSafe.Eligible) -Message "Large model should remain write-ineligible without exact write evidence."
        Assert-True -Condition ($large.LaneScores.PlanOnly.Score -gt $small.LaneScores.PlanOnly.Score) -Message "Larger fitting validated planner should receive the higher plan score."
        Assert-True -Condition ($large.LaneScores.DeepReview.Score -gt $small.LaneScores.DeepReview.Score) -Message "Larger fitting validated reviewer should receive the higher review score."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "recommended agent config generation writes local-only config" {
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "recommended-config-fixture-$([guid]::NewGuid())"
    $targetRoot = Join-Path ([System.IO.Path]::GetTempPath()) "recommended-config-target-$([guid]::NewGuid())"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null
        New-Item -ItemType Directory -Force -Path $targetRoot | Out-Null
        New-Item -ItemType Directory -Force -Path (Join-Path $targetRoot ".continue") | Out-Null
        Copy-Item -LiteralPath (Join-Path $repoRoot ".continue/config.yaml") -Destination (Join-Path $targetRoot ".continue/config.yaml") -Force

        $recommendationPath = Join-Path $tempRoot "recommendation.json"
        @"
{
  "Recommendation": {
    "Status": "recommended",
    "WriteSafeModel": "qwen3.5:9b",
    "PlanOnlyModel": "devstral-small-2:24b",
    "DeepReviewModel": "qwen3-coder:30b"
  },
  "ContinueProfiles": {
    "WriteSafe": {"Model":"qwen3.5:9b","Roles":["chat","edit","apply"],"ContextLength":16384,"MaxTokens":2048,"KeepAlive":1800},
    "PlanOnly": {"Model":"devstral-small-2:24b","Roles":["chat"],"ContextLength":16384,"MaxTokens":2048,"KeepAlive":1800},
    "DeepReview": {"Model":"qwen3-coder:30b","Roles":["chat"],"ContextLength":32768,"MaxTokens":4096,"KeepAlive":1800}
  }
}
"@ | Set-Content -LiteralPath $recommendationPath

        $dryRun = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/apply-recommended-agent-config.ps1") `
            -Arguments @("-TargetRepo", $targetRoot, "-RecommendationPath", $recommendationPath, "-DryRun")
        Assert-Equal -Actual $dryRun.ExitCode -Expected 0 -Message "Apply recommendation dry run should succeed."
        Assert-True -Condition ($dryRun.Output -match "Would apply hardware-aware recommendation") -Message "Dry run should describe the local config write."

        $apply = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/apply-recommended-agent-config.ps1") `
            -Arguments @("-TargetRepo", $targetRoot, "-RecommendationPath", $recommendationPath, "-OllamaBaseUrl", "http://example.local:11434")
        Assert-Equal -Actual $apply.ExitCode -Expected 0 -Message "Apply recommendation should succeed."

        $localConfigPath = Join-Path $targetRoot ".continue/config.local.yaml"
        Assert-True -Condition (Test-Path -LiteralPath $localConfigPath) -Message "Local config should be written."
        $localConfig = Get-Content -LiteralPath $localConfigPath -Raw
        Assert-True -Condition ($localConfig -match "1 - WRITE SAFE - qwen3\.5:9b") -Message "Local config should include WRITE SAFE lane."
        Assert-True -Condition ($localConfig -match "2 - PLAN ONLY - devstral-small-2:24b") -Message "Local config should include PLAN ONLY lane."
        Assert-True -Condition ($localConfig -match "3 - DEEP REVIEW - qwen3-coder:30b") -Message "Local config should include DEEP REVIEW lane."
        Assert-True -Condition ($localConfig -match "apiBase: http://example.local:11434") -Message "Local config should include the local-only endpoint when requested."
        Assert-True -Condition ($localConfig -notmatch [regex]::Escape($recommendationPath)) -Message "Local config should not record the recommendation file path."

        $globalConfigPath = Join-Path $tempRoot "global-config.yaml"
        $globalApply = Invoke-CommandCapture `
            -FilePath (Join-Path $repoRoot "scripts/apply-recommended-agent-config.ps1") `
            -Arguments @("-TargetRepo", $targetRoot, "-RecommendationPath", $recommendationPath, "-OllamaBaseUrl", "http://example.local:11434", "-GlobalConfig", "-GlobalConfigPath", $globalConfigPath)
        Assert-Equal -Actual $globalApply.ExitCode -Expected 0 -Message "Apply recommendation should write global config when requested."
        Assert-True -Condition (Test-Path -LiteralPath $globalConfigPath) -Message "Global config should be written when requested."
        $globalConfig = Get-Content -LiteralPath $globalConfigPath -Raw
        Assert-True -Condition ($globalConfig -match "1 - WRITE SAFE - qwen3\.5:9b") -Message "Global config should include generated model lanes."
        Assert-True -Condition ($globalConfig -match "prompts/repository-discovery\.md") -Message "Global config should include prompt references."
        Assert-True -Condition ($globalConfig -notmatch "file://\./") -Message "Global config should not contain project-relative file URIs."
        Assert-True -Condition ($globalConfig -notmatch "^rules:") -Message "Global config should omit rules by default."
        Assert-True -Condition ($globalConfig -notmatch [regex]::Escape($recommendationPath)) -Message "Global config should not record the recommendation file path."

        $script = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/apply-recommended-agent-config.ps1") -Raw
        $sharedScript = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/apply-recommended-agent-config.shared.sh") -Raw
        $doc = Get-Content -LiteralPath (Join-Path $repoRoot "docs/hardware-aware-recommendations.md") -Raw
        Assert-True -Condition ($script -match "GlobalConfig") -Message "PowerShell apply script should support global config output."
        Assert-True -Condition ($sharedScript -match "--global-config") -Message "Bash apply script should support global config output."
        Assert-True -Condition ($doc -match "global Continue config") -Message "Docs should explain global config generation."
        Assert-True -Condition ($doc -match "Do not commit this file") -Message "Docs should warn not to commit local config."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $targetRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "shared asset installation docs define centralized config strategy" {
    $docPath = Join-Path $repoRoot "docs/shared-asset-installation.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $todoPath = Join-Path $repoRoot "TODO.md"
    $hardwareDocPath = Join-Path $repoRoot "docs/hardware-aware-recommendations.md"
    $strategyPath = Join-Path $repoRoot "docs/config-generation-strategy.md"
    $surfaceBundlePath = Join-Path $repoRoot "docs/surface-specific-config-bundles.md"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Shared asset installation doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $strategyPath) -Message "Config generation strategy doc should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw
    $hardwareDoc = Get-Content -LiteralPath $hardwareDocPath -Raw
    $strategy = Get-Content -LiteralPath $strategyPath -Raw
    $surfaceBundle = Get-Content -LiteralPath $surfaceBundlePath -Raw

    Assert-True -Condition ($doc -match "Project-Local Mode") -Message "Shared asset doc should preserve project-local mode."
    Assert-True -Condition ($doc -match "Shared-Assets Mode") -Message "Shared asset doc should define shared-assets mode."
    Assert-True -Condition ($doc -match "SharedAssetsPath") -Message "Shared asset doc should define explicit path option."
    Assert-True -Condition ($doc -match "file://\./") -Message "Shared asset doc should warn against project-relative global references."
    Assert-True -Condition ($doc -match "duplicate rule") -Message "Shared asset doc should cover duplicate-rule behavior."
    Assert-True -Condition ($doc -match "Rollback") -Message "Shared asset doc should include rollback guidance."
    Assert-True -Condition ($engineeringIndex -match "docs/shared-asset-installation.md") -Message "Engineering index should link shared asset doc."
    Assert-True -Condition ($engineeringIndex -match "docs/config-generation-strategy.md") -Message "Engineering index should link config generation strategy."
    Assert-True -Condition ($hardwareDoc -match "docs/shared-asset-installation.md") -Message "Hardware-aware docs should link shared asset planning."
    Assert-True -Condition ($hardwareDoc -match "docs/config-generation-strategy.md") -Message "Hardware-aware docs should link config generation strategy."
    Assert-True -Condition ($doc -match "docs/config-generation-strategy.md") -Message "Shared asset docs should link config generation strategy."
    Assert-True -Condition ($surfaceBundle -match "docs/config-generation-strategy.md") -Message "Surface bundle docs should link config generation strategy."
    Assert-True -Condition ($strategy -match "Project-local assets") -Message "Config strategy should include project-local assets."
    Assert-True -Condition ($strategy -match "Shared assets") -Message "Config strategy should include shared assets."
    Assert-True -Condition ($strategy -match "config/agent-surface-solutions\.json") -Message "Config strategy should reference surface solution status."
    Assert-True -Condition ($strategy -match "ModelLanes") -Message "Config strategy should reference the reusable model lane contract."
    Assert-True -Condition ($strategy -match "ContinueProfiles") -Message "Config strategy should keep ContinueProfiles scoped to Continue."
    Assert-True -Condition ($strategy -match 'Do not generate config for a surface with `planned` or `blocked`') -Message "Config strategy should keep future surfaces evidence-gated."
    Assert-True -Condition ($todo -match "centralized shared asset") -Message "TODO should track centralized shared asset work."
    Assert-True -Condition ($todo -match "\[x\] Add config-generation strategy") -Message "TODO should mark config generation strategy complete."
    Assert-True -Condition ($roadmap -match "centralized shared asset") -Message "Roadmap should track centralized shared asset work."
}
Invoke-PackTest "workflow registry defines stable UI entry points" {
    $registryPath = Join-Path $repoRoot "config/workflows.json"
    $envelopeContractPath = Join-Path $repoRoot "config/workflow-envelope-contract.json"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $linuxDispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.linux.sh"
    $macosDispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.macos.sh"
    $sharedShellDispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.shared.sh"
    $docPath = Join-Path $repoRoot "docs/workflow-registry.md"
    $envelopeDocPath = Join-Path $repoRoot "docs/workflow-envelope-contract.md"
    $consolidationPath = Join-Path $repoRoot "docs/script-consolidation-plan.md"
    $appendixPath = Join-Path $repoRoot "docs/script-reference-appendix.md"
    $autonomousQueuePath = Join-Path $repoRoot "docs/autonomous-maintainer-queue.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $registryPath) -Message "Workflow registry should exist."
    Assert-True -Condition (Test-Path -LiteralPath $envelopeContractPath) -Message "Workflow envelope contract should exist."
    Assert-True -Condition (Test-Path -LiteralPath $dispatcherPath) -Message "Workflow dispatcher should exist."
    Assert-True -Condition (Test-Path -LiteralPath $linuxDispatcherPath) -Message "Linux workflow dispatcher should exist."
    Assert-True -Condition (Test-Path -LiteralPath $macosDispatcherPath) -Message "macOS workflow dispatcher should exist."
    Assert-True -Condition (Test-Path -LiteralPath $sharedShellDispatcherPath) -Message "Shared shell workflow dispatcher should exist."
    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Workflow registry docs should exist."
    Assert-True -Condition (Test-Path -LiteralPath $envelopeDocPath) -Message "Workflow envelope docs should exist."
    Assert-True -Condition (Test-Path -LiteralPath $consolidationPath) -Message "Script consolidation plan should exist."
    Assert-True -Condition (Test-Path -LiteralPath $appendixPath) -Message "Script reference appendix should exist."
    Assert-True -Condition (Test-Path -LiteralPath $autonomousQueuePath) -Message "Autonomous maintainer queue docs should exist."

    $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
    $envelopeContract = Get-Content -LiteralPath $envelopeContractPath -Raw | ConvertFrom-Json
    $doc = Get-Content -LiteralPath $docPath -Raw
    $envelopeDoc = Get-Content -LiteralPath $envelopeDocPath -Raw
    $consolidation = Get-Content -LiteralPath $consolidationPath -Raw
    $appendix = Get-Content -LiteralPath $appendixPath -Raw
    $autonomousQueue = Get-Content -LiteralPath $autonomousQueuePath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw
    $allowedSafetyLevels = @("read-only", "network-read", "network-write", "controlled-write", "approved-write")
    $requiredWorkflowIds = @(
        "profile-local-hardware",
        "discover-online-models",
        "generate-model-scorecard",
        "generate-evidence-dashboard",
        "get-beginner-setup-plan",
        "show-haven-42-menu",
        "show-workflow-chooser",
        "test-local-agent-models",
        "recommend-agent-config",
        "apply-agent-config",
        "classify-project",
        "install-pack-assets",
        "generate-runtime-context",
        "run-runtime-validation",
        "test-local-agent-health",
        "cleanup-local-agent-artifacts",
        "test-agent-cli-surface",
        "validate-pack",
        "test-pack",
        "test-release-readiness",
        "verify-hosted-ci"
    )

    Assert-Equal -Actual $registry.schemaVersion -Expected 1 -Message "Workflow registry schema version changed."
    Assert-Equal -Actual $envelopeContract.schemaVersion -Expected 1 -Message "Workflow envelope schema version changed."
    foreach ($eventType in @("accepted", "progress", "warning", "result", "error")) {
        Assert-True -Condition ($eventType -in @($envelopeContract.response.eventTypes)) -Message "Workflow envelope should define event type $eventType."
    }
    Assert-True -Condition (-not [bool]$envelopeContract.privacy.argumentValuesReturnedByDefault) -Message "Workflow envelope should omit argument values by default."
    Assert-True -Condition (-not [bool]$envelopeContract.privacy.childOutputReturnedByDefault) -Message "Workflow envelope should omit child output by default."
    Assert-True -Condition ($registry.workflows.Count -ge 10) -Message "Workflow registry should include core workflows."

    $ids = @{}
    foreach ($workflow in $registry.workflows) {
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($workflow.id)) -Message "Workflow should include id."
        Assert-True -Condition (-not $ids.ContainsKey($workflow.id)) -Message "Workflow id should be unique: $($workflow.id)"
        $ids[$workflow.id] = $true

        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($workflow.name)) -Message "Workflow should include name: $($workflow.id)"
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($workflow.purpose)) -Message "Workflow should include purpose: $($workflow.id)"
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($workflow.category)) -Message "Workflow should include category: $($workflow.id)"
        Assert-True -Condition ($workflow.safetyLevel -in $allowedSafetyLevels) -Message "Workflow has unsupported safety level: $($workflow.id)"
        Assert-True -Condition ($null -ne $workflow.uiReady) -Message "Workflow should state UI readiness: $($workflow.id)"
        Assert-True -Condition ($workflow.inputs.Count -gt 0) -Message "Workflow should list inputs: $($workflow.id)"
        Assert-True -Condition ($workflow.outputs.Count -gt 0) -Message "Workflow should list outputs: $($workflow.id)"
        Assert-True -Condition ($appendix -match [regex]::Escape(('`' + $workflow.id + '`'))) -Message "Script appendix should cover workflow: $($workflow.id)"
        Assert-True -Condition ($appendix -match [regex]::Escape(('`' + $workflow.safetyLevel + '`'))) -Message "Script appendix should include safety level for workflow: $($workflow.id)"

        foreach ($os in @("windows", "linux", "macos")) {
            $entry = $workflow.entryPoints.$os
            Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($entry)) -Message "Workflow should include $os entry point: $($workflow.id)"
            Assert-True -Condition ($entry -notmatch "^[A-Za-z]:|^/|\\|\.\.") -Message "Workflow entry point should be repository-relative and slash-normalized: $entry"
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $entry)) -Message "Workflow entry point should exist: $entry"
        }
        Assert-True -Condition ($appendix -match [regex]::Escape(('`' + $workflow.entryPoints.windows + '`'))) -Message "Script appendix should include Windows entry point for workflow: $($workflow.id)"

        $serialized = $workflow | ConvertTo-Json -Depth 20
        Assert-True -Condition ($serialized -notmatch "192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|localhost|Users\\|OneDrive|itama|token|secret") -Message "Workflow registry should stay sanitized: $($workflow.id)"
    }

    foreach ($id in $requiredWorkflowIds) {
        Assert-True -Condition $ids.ContainsKey($id) -Message "Workflow registry should include $id."
    }

    Assert-True -Condition ($doc -match "Safety Levels") -Message "Workflow registry docs should explain safety levels."
    Assert-True -Condition ($doc -match "UI Direction") -Message "Workflow registry docs should explain UI direction."
    Assert-True -Condition ($doc -match "config/workflows\.json") -Message "Workflow registry docs should reference the JSON file."
    Assert-True -Condition ($doc -match "docs/workflow-chooser.md") -Message "Workflow registry docs should link workflow chooser."
    Assert-True -Condition ($doc -match "docs/script-consolidation-plan.md") -Message "Workflow registry docs should link script consolidation plan."
    Assert-True -Condition ($doc -match "scripts/invoke-workflow\.ps1") -Message "Workflow registry docs should reference the dispatcher."
    Assert-True -Condition ($doc -match "scripts/invoke-workflow\.\*\.sh") -Message "Workflow registry docs should reference cross-platform dispatchers."
    Assert-True -Condition ($doc -match "-List") -Message "Workflow registry docs should document dispatcher list mode."
    Assert-True -Condition ($doc -match "-DryRun") -Message "Workflow registry docs should document dispatcher dry-run mode."
    Assert-True -Condition ($doc -match "Versioned Automation Envelope") -Message "Workflow registry docs should explain envelope mode."
    Assert-True -Condition ($envelopeDoc -match "Privacy Boundary") -Message "Workflow envelope docs should explain privacy handling."
    Assert-True -Condition ($envelopeDoc -match "-RequestJson" -and $envelopeDoc -match "--request-json") -Message "Workflow envelope docs should include Windows and native shell examples."
    Assert-True -Condition ($doc -match "docs/autonomous-maintainer-queue.md") -Message "Workflow registry docs should link autonomous maintainer queue."
    Assert-True -Condition ($appendix -match "Workflow Reference") -Message "Script appendix should include workflow reference table."
    Assert-True -Condition ($appendix -match "docs/haven-42-menu.md") -Message "Script appendix should point beginners to the guided menu."
    Assert-True -Condition ($appendix -match "Maintenance Rule") -Message "Script appendix should define maintenance rule."
    Assert-True -Condition ($engineeringIndex -match "docs/workflow-registry.md") -Message "Engineering index should link workflow registry docs."
    Assert-True -Condition ($engineeringIndex -match "docs/workflow-chooser.md") -Message "Engineering index should link workflow chooser docs."
    Assert-True -Condition ($engineeringIndex -match "docs/script-consolidation-plan.md") -Message "Engineering index should link script consolidation plan."
    Assert-True -Condition ($engineeringIndex -match "docs/script-reference-appendix.md") -Message "Engineering index should link script appendix."
    Assert-True -Condition ($engineeringIndex -match "docs/autonomous-maintainer-queue.md") -Message "Engineering index should link autonomous maintainer queue."
    Assert-True -Condition ($autonomousQueue -match "Safe Without Prompt") -Message "Autonomous queue should define safe autonomous work."
    Assert-True -Condition ($autonomousQueue -match "Needs Explicit Input") -Message "Autonomous queue should define input boundaries."
    Assert-True -Condition ($autonomousQueue -match "docs/script-consolidation-plan.md") -Message "Autonomous queue should link script consolidation plan."
    Assert-True -Condition ($autonomousQueue -match "scripts/test-pack.ps1") -Message "Autonomous queue should require pack tests."
    Assert-True -Condition ($autonomousQueue -match "git status --short --branch") -Message "Autonomous queue should start from git status."
    Assert-True -Condition ($autonomousQueue -match "verify-hosted-ci\.ps1 -CommitSha <full-sha>") -Message "Autonomous queue should require exact-SHA hosted GitHub Actions verification after push."
    Assert-True -Condition ($autonomousQueue -match "gh run watch --exit-status") -Message "Autonomous queue should require watching the exact pushed GitHub Actions run."
    Assert-True -Condition ($autonomousQueue -match "exact commit SHA and run URL") -Message "Autonomous queue should require reporting the pushed commit and hosted CI run URL."
    Assert-True -Condition ($consolidation -match "shared engines") -Message "Script consolidation plan should define shared engine direction."
    Assert-True -Condition ($consolidation -match "thin wrappers") -Message "Script consolidation plan should define thin wrapper direction."
    Assert-True -Condition ($consolidation -match "config/workflows\.json") -Message "Script consolidation plan should reference workflow registry."
    Assert-True -Condition ($consolidation -match "scripts/invoke-workflow\.ps1") -Message "Script consolidation plan should reference workflow dispatcher."
    Assert-True -Condition ($consolidation -match "scripts/invoke-workflow\.\*\.sh") -Message "Script consolidation plan should reference cross-platform workflow dispatchers."
    Assert-True -Condition ($consolidation -match "Do Not Consolidate Yet") -Message "Script consolidation plan should define no-consolidate-yet cases."
    Assert-True -Condition ($consolidation -match "test-agent-cli-surface-models") -Message "Script consolidation plan should cover shared agent CLI testing."
    Assert-True -Condition ($consolidation -match "Aider" -and $consolidation -match "OpenCode") -Message "Script consolidation plan should cover maintained agent wrappers."
    Assert-True -Condition ($consolidation -match "scripts/test-pack\.ps1") -Message "Script consolidation plan should require pack tests."
    Assert-True -Condition ($roadmap -match "workflow registry") -Message "Roadmap should track workflow registry work."
    Assert-True -Condition ($roadmap -match "PowerShell/Linux/macOS dispatchers are done") -Message "Roadmap should track cross-platform dispatcher work."
    Assert-True -Condition ($roadmap -match "Script consolidation planning is documented") -Message "Roadmap should track script consolidation planning."
    Assert-True -Condition ($todo -match "workflow registry") -Message "TODO should track workflow registry work."
    Assert-True -Condition ($todo -match "\[x\] Add cross-platform workflow dispatcher wrappers") -Message "TODO should mark cross-platform dispatchers complete."
    Assert-True -Condition ($todo -match "\[x\] Define a versioned workflow request") -Message "TODO should mark the workflow envelope contract complete."
    Assert-True -Condition ($todo -match "\[x\] Add a script consolidation plan") -Message "TODO should mark script consolidation planning complete."
    Assert-True -Condition ($todo -match "\[x\] Consolidate the onboarding/navigation script family") -Message "TODO should mark the first script-family consolidation complete."
    Assert-True -Condition ($todo -match "\[x\] Replace the no-PowerShell informational fallback") -Message "TODO should mark native onboarding rendering complete."

    $listResult = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-List", "-Json")
    Assert-Equal -Actual $listResult.ExitCode -Expected 0 -Message "Workflow dispatcher list mode should succeed. Output: $($listResult.Output)"
    Assert-True -Condition ($listResult.Output -match '"Id":\s*"validate-pack"') -Message "Workflow dispatcher list output should include validate-pack."

    $dryRunResult = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "validate-pack", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-ExpectedVersion","0.3.0"]')
    Assert-Equal -Actual $dryRunResult.ExitCode -Expected 0 -Message "Workflow dispatcher dry run should succeed."
    Assert-True -Condition ($dryRunResult.Output -match "scripts/validate-pack\.ps1") -Message "Workflow dispatcher dry run should resolve validate-pack script."
    Assert-True -Condition ($dryRunResult.Output -match "read-only") -Message "Workflow dispatcher dry run should include safety level."
    Assert-True -Condition ($dryRunResult.Output -match "ExpectedVersion") -Message "Workflow dispatcher dry run should preserve passthrough arguments."

    $requestJson = @{ schemaVersion = 1; requestId = "pack-test"; workflowId = "validate-pack"; platform = "windows"; dryRun = $true; arguments = @("-ExpectedVersion", "0.3.0") } | ConvertTo-Json -Compress
    $envelopeResult = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-RequestJson", $requestJson)
    Assert-Equal -Actual $envelopeResult.ExitCode -Expected 0 -Message "PowerShell workflow request envelope should succeed."
    $envelope = $envelopeResult.Output | ConvertFrom-Json
    Assert-Equal -Actual $envelope.SchemaVersion -Expected 1 -Message "PowerShell workflow response should use schema v1."
    Assert-Equal -Actual $envelope.Status -Expected "planned" -Message "PowerShell dry-run envelope should be planned."
    Assert-Equal -Actual $envelope.Workflow.ArgumentCount -Expected 2 -Message "PowerShell envelope should report argument count."
    Assert-True -Condition (-not $envelope.Result.Invoked) -Message "PowerShell dry-run envelope should not invoke the workflow."
    Assert-True -Condition ($envelopeResult.Output -notmatch "ExpectedVersion") -Message "PowerShell envelope should not echo argument values by default."
    Assert-True -Condition ("warning" -in @($envelope.Events.Type)) -Message "PowerShell dry-run envelope should include a warning event."

    $badRequestJson = '{"schemaVersion":1,"requestId":"pack-error","workflowId":"missing-workflow","platform":"windows","dryRun":true,"arguments":[]}'
    $errorEnvelopeResult = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-RequestJson", $badRequestJson)
    Assert-True -Condition ($errorEnvelopeResult.ExitCode -ne 0) -Message "PowerShell workflow envelope should preserve failure exit codes."
    Assert-True -Condition ($errorEnvelopeResult.Output -match '"type":\s*"error"') -Message "PowerShell workflow failure should return an error event."
    Assert-True -Condition ($errorEnvelopeResult.Output -match '"requestId":\s*"pack-error"') -Message "PowerShell workflow failure should preserve the request id."
    Assert-True -Condition ($envelopeResult.Output -cmatch '"schemaVersion"' -and $envelopeResult.Output -cnotmatch '"SchemaVersion"') -Message "PowerShell envelope keys should match the lower-camel-case cross-platform wire format."

    $executionRequestJson = @{ schemaVersion = 1; requestId = "pack-execution"; workflowId = "validate-pack"; platform = "windows"; dryRun = $false; arguments = @("-ExpectedVersion", "0.3.0") } | ConvertTo-Json -Compress
    $executionEnvelopeResult = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-RequestJson", $executionRequestJson)
    Assert-Equal -Actual $executionEnvelopeResult.ExitCode -Expected 0 -Message "PowerShell workflow envelope should preserve named arguments during execution."
    $executionEnvelope = $executionEnvelopeResult.Output | ConvertFrom-Json
    Assert-Equal -Actual $executionEnvelope.status -Expected "succeeded" -Message "PowerShell execution envelope should report success."
    Assert-True -Condition ([bool]$executionEnvelope.result.invoked) -Message "PowerShell execution envelope should report invocation."
    Assert-True -Condition ($executionEnvelope.result.outputLineCount -gt 0) -Message "PowerShell execution envelope should report captured output count."
    Assert-True -Condition ("output" -notin @($executionEnvelope.result.PSObject.Properties.Name)) -Message "PowerShell execution envelope should omit child output by default."

    $sharedShell = Get-Content -LiteralPath $sharedShellDispatcherPath -Raw
    $linuxDispatcher = Get-Content -LiteralPath $linuxDispatcherPath -Raw
    $macosDispatcher = Get-Content -LiteralPath $macosDispatcherPath -Raw
    Assert-True -Condition ($sharedShell -match "config/workflows\.json") -Message "Shared shell dispatcher should read workflow registry."
    Assert-True -Condition ($sharedShell -match "Workflow not found") -Message "Shared shell dispatcher should report unknown workflows."
    Assert-True -Condition ($sharedShell -notmatch "pwsh") -Message "Shared shell dispatcher should not require PowerShell."
    Assert-True -Condition ($linuxDispatcher -match "invoke-workflow\.shared\.sh" -and $linuxDispatcher -match "--platform linux") -Message "Linux dispatcher should delegate to shared dispatcher."
    Assert-True -Condition ($macosDispatcher -match "invoke-workflow\.shared\.sh" -and $macosDispatcher -match "--platform macos") -Message "macOS dispatcher should delegate to shared dispatcher."

    $testBash = Get-TestBashPath
    $canRunShellDispatcher = $false
    if ($testBash) {
        $previousErrorActionPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = "Continue"
            & $testBash -c "python3 --version" *> $null
            $canRunShellDispatcher = $LASTEXITCODE -eq 0
        }
        finally {
            $ErrorActionPreference = $previousErrorActionPreference
        }
    }
    if ($canRunShellDispatcher) {
        $linuxListResult = & $testBash $linuxDispatcherPath --list --json 2>&1
        $linuxListText = $linuxListResult | Out-String
        Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Linux workflow dispatcher list mode should succeed."
        Assert-True -Condition ($linuxListText -match '"Id":\s*"validate-pack"|\"Id\":\"validate-pack\"') -Message "Linux workflow dispatcher list output should include validate-pack."

        $linuxDryRunResult = & $testBash $linuxDispatcherPath --workflow-id validate-pack --dry-run --json --workflow-arguments-json '["--expected-version","0.3.0"]' 2>&1
        $linuxDryRunText = $linuxDryRunResult | Out-String
        Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Linux workflow dispatcher dry run should succeed."
        Assert-True -Condition ($linuxDryRunText -match "scripts/validate-pack\.linux\.sh") -Message "Linux workflow dispatcher should resolve Linux validate-pack script."
        Assert-True -Condition ($linuxDryRunText -match "read-only") -Message "Linux workflow dispatcher dry run should include safety level."
        Assert-True -Condition ($linuxDryRunText -match "expected-version") -Message "Linux workflow dispatcher dry run should preserve passthrough arguments."

        $linuxRequest = '{"schemaVersion":1,"requestId":"pack-bash","workflowId":"validate-pack","platform":"linux","dryRun":true,"arguments":["--expected-version","0.3.0"]}'
        $linuxEnvelopeResult = & $testBash $linuxDispatcherPath --request-json $linuxRequest 2>&1
        $linuxEnvelopeText = $linuxEnvelopeResult | Out-String
        Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Linux workflow request envelope should succeed."
        $linuxEnvelope = $linuxEnvelopeText | ConvertFrom-Json
        Assert-Equal -Actual $linuxEnvelope.schemaVersion -Expected 1 -Message "Linux workflow response should use schema v1."
        Assert-Equal -Actual $linuxEnvelope.status -Expected "planned" -Message "Linux dry-run envelope should be planned."
        Assert-True -Condition ($linuxEnvelopeText -notmatch "expected-version") -Message "Linux envelope should not echo argument values by default."

        $macosDryRunResult = & $testBash $macosDispatcherPath --workflow-id validate-pack --dry-run --json 2>&1
        $macosDryRunText = $macosDryRunResult | Out-String
        Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "macOS workflow dispatcher dry run should succeed."
        Assert-True -Condition ($macosDryRunText -match "scripts/validate-pack\.macos\.sh") -Message "macOS workflow dispatcher should resolve macOS validate-pack script."
    }

    $missingResult = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "missing-workflow", "-DryRun")
    Assert-True -Condition ($missingResult.ExitCode -ne 0) -Message "Workflow dispatcher should fail for an unknown workflow."
    Assert-True -Condition ($missingResult.Output -match "Workflow not found") -Message "Workflow dispatcher should report an unknown workflow."
}
Invoke-PackTest "agent surface capability matrix preserves parity" {
    $matrixPath = Join-Path $repoRoot "config/agent-surface-capabilities.json"
    $registryPath = Join-Path $repoRoot "config/workflows.json"
    $docPath = Join-Path $repoRoot "docs/agent-surface-capability-parity.md"
    $optionsPath = Join-Path $repoRoot "docs/agent-surface-options.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $matrixPath) -Message "Agent surface capability matrix should exist."
    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Agent surface capability parity doc should exist."

    $matrix = Get-Content -LiteralPath $matrixPath -Raw | ConvertFrom-Json
    $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
    $doc = Get-Content -LiteralPath $docPath -Raw
    $options = Get-Content -LiteralPath $optionsPath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw

    $allowedStatuses = @($matrix.statusLevels)
    $workflowIds = @{}
    foreach ($workflow in $registry.workflows) {
        $workflowIds[$workflow.id] = $true
    }

    Assert-Equal -Actual $matrix.schemaVersion -Expected 1 -Message "Agent surface capability schema version changed."
    Assert-True -Condition ($matrix.activities.Count -ge 8) -Message "Capability matrix should track core activities."
    Assert-True -Condition ($matrix.surfaces.Count -ge 4) -Message "Capability matrix should track maintained and documentation-only candidate agent surfaces."
    Assert-True -Condition (@($matrix.supportTiers) -notcontains "quarantined") -Message "Capability matrix should not retain a quarantine tier after failed integrations are removed."
    Assert-True -Condition (@($matrix.supportTiers) -notcontains "historical") -Message "Capability matrix should not retain retired integrations as active metadata."

    foreach ($requiredSurface in @("continue", "aider", "opencode", "openhands")) {
        Assert-True -Condition (@($matrix.surfaces | Where-Object { $_.id -eq $requiredSurface }).Count -eq 1) -Message "Capability matrix should include $requiredSurface."
    }

    foreach ($surface in $matrix.surfaces) {
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.id)) -Message "Surface should include id."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.name)) -Message "Surface should include name: $($surface.id)"
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.currentValidationLevel)) -Message "Surface should include validation level: $($surface.id)"
        Assert-True -Condition ($surface.supportTier -in @($matrix.supportTiers)) -Message "$($surface.id) should use a known support tier."
        Assert-True -Condition ($surface.showInDefaultMenu -is [bool]) -Message "$($surface.id) should define menu visibility."

        foreach ($activity in $matrix.activities) {
            $entry = $surface.activities.$activity
            Assert-True -Condition ($null -ne $entry) -Message "$($surface.id) should track $activity."
            Assert-True -Condition ($entry.status -in $allowedStatuses) -Message "$($surface.id) $activity should use a known status."
            Assert-True -Condition ($null -ne $entry.entryPoints) -Message "$($surface.id) $activity should include entry point list."
            Assert-True -Condition ($entry.evidence.Count -gt 0) -Message "$($surface.id) $activity should include evidence references."

            foreach ($entryPoint in @($entry.entryPoints)) {
                Assert-True -Condition $workflowIds.ContainsKey($entryPoint) -Message "$($surface.id) $activity should reference known workflow $entryPoint."
            }

            foreach ($evidence in @($entry.evidence)) {
                Assert-True -Condition ($evidence -notmatch "^[A-Za-z]:|^/|\\|\.\.|192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|Users|OneDrive|itama|token|secret") -Message "$($surface.id) $activity evidence should stay sanitized: $evidence"
                Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $evidence)) -Message "$($surface.id) $activity evidence should exist: $evidence"
            }
        }
    }

    $openCode = @($matrix.surfaces | Where-Object id -eq "opencode")[0]
    Assert-True -Condition ($openCode.supportTier -eq "supported" -and $openCode.activities.install.status -eq "supported" -and $openCode.activities.configure.status -eq "supported" -and $openCode.activities.test.status -eq "validated") -Message "OpenCode capability status should match its supported adapter evidence."

    Assert-True -Condition ($doc -match "Install") -Message "Parity doc should mention install activity."
    Assert-True -Condition ($doc -match "Configure") -Message "Parity doc should mention configure activity."
    Assert-True -Condition ($doc -match "Test") -Message "Parity doc should mention test activity."
    Assert-True -Condition ($doc -match "config/agent-surface-capabilities\.json") -Message "Parity doc should point to matrix."
    Assert-True -Condition ($options -match "Compatibility Matrix") -Message "Surface options doc should retain compatibility matrix."
    Assert-True -Condition ($todo -match "surface-specific config") -Message "TODO should track surface-specific config work."
}
Invoke-PackTest "workflow chooser summarizes registry commands" {
    $scriptPath = Join-Path $repoRoot "scripts/show-workflow-chooser.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $registryPath = Join-Path $repoRoot "config/workflows.json"
    $docPath = Join-Path $repoRoot "docs/workflow-chooser.md"
    $menuDocPath = Join-Path $repoRoot "docs/haven-42-menu.md"
    $appendixPath = Join-Path $repoRoot "docs/script-reference-appendix.md"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "workflow-chooser-test-$([guid]::NewGuid())"
    $jsonPath = Join-Path $tempRoot "workflow-chooser.json"
    $markdownPath = Join-Path $tempRoot "workflow-chooser.md"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Platform", "windows", "-OutputPath", $jsonPath, "-MarkdownOutputPath", $markdownPath, "-AsJson")
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Workflow chooser generation should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $jsonPath) -Message "Workflow chooser should write JSON output."
        Assert-True -Condition (Test-Path -LiteralPath $markdownPath) -Message "Workflow chooser should write Markdown output."

        $report = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
        $markdown = Get-Content -LiteralPath $markdownPath -Raw
        $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
        $doc = Get-Content -LiteralPath $docPath -Raw
        $menuDoc = Get-Content -LiteralPath $menuDocPath -Raw
        $appendix = Get-Content -LiteralPath $appendixPath -Raw

        Assert-Equal -Actual $report.SchemaVersion -Expected 1 -Message "Workflow chooser schema version should be stable."
        Assert-Equal -Actual $report.SourceWorkflowRegistry -Expected "config/workflows.json" -Message "Workflow chooser should identify source registry."
        Assert-Equal -Actual $report.WorkflowCount -Expected @($registry.workflows).Count -Message "Workflow chooser should cover every registered workflow."
        Assert-True -Condition ($report.UiReadyCount -ge 1) -Message "Workflow chooser should count UI-ready workflows."
        Assert-True -Condition (@($report.Workflows | Where-Object { $_.Id -eq "show-haven-42-menu" -and $_.Reference -eq "docs/haven-42-menu.md" }).Count -eq 1) -Message "Workflow chooser should include guided menu workflow."
        Assert-True -Condition (@($report.Workflows | Where-Object { $_.Id -eq "show-workflow-chooser" -and $_.Reference -eq "docs/workflow-chooser.md" }).Count -eq 1) -Message "Workflow chooser should reference its own docs."
        Assert-True -Condition (@($report.Workflows | Where-Object { $_.Id -eq "build-release-package" -and $_.UiReady -eq $false }).Count -eq 1) -Message "Workflow chooser should include non-UI workflows."
        Assert-True -Condition (@($report.Workflows | Where-Object { $_.Command -match "scripts\\show-workflow-chooser\.ps1" }).Count -eq 1) -Message "Workflow chooser should include its Windows command."

        foreach ($workflow in @($registry.workflows)) {
            Assert-True -Condition (@($report.Workflows | Where-Object { $_.Id -eq $workflow.id }).Count -eq 1) -Message "Workflow chooser should include $($workflow.id)."
        }

        Assert-True -Condition ($markdown -match "Workflow Chooser") -Message "Workflow chooser markdown should include title."
        Assert-True -Condition ($markdown -match "docs/script-reference-appendix.md") -Message "Workflow chooser markdown should link appendix."
        Assert-True -Condition ($doc -match "config/workflows\.json") -Message "Workflow chooser docs should reference workflow registry."
        Assert-True -Condition ($menuDoc -match "docs/workflow-chooser.md") -Message "Haven 42 menu docs should link workflow chooser."
        Assert-True -Condition ($appendix -match "show-workflow-chooser") -Message "Script appendix should cover workflow chooser."
        Assert-True -Condition ($result.Output -notmatch "192\.168\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[0-1])\.[0-9]{1,3}\.[0-9]{1,3}|Users\\|OneDrive|itama|token|secret") -Message "Workflow chooser output should stay sanitized."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "show-workflow-chooser", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-AsJson"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve workflow chooser."
        Assert-True -Condition ($dispatch.Output -match "scripts/show-workflow-chooser\.ps1") -Message "Dispatcher should point at the workflow chooser script."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "onboarding generators share common engines" {
    $modulePath = Join-Path $repoRoot "scripts/OnboardingGuidance.psm1"
    $dispatcherPath = Join-Path $repoRoot "scripts/onboarding-guidance.shared.sh"
    $nativeRendererPath = Join-Path $repoRoot "scripts/onboarding-guidance.py"
    $module = Get-Content -LiteralPath $modulePath -Raw
    $dispatcher = Get-Content -LiteralPath $dispatcherPath -Raw
    $nativeRenderer = Get-Content -LiteralPath $nativeRendererPath -Raw

    foreach ($scriptName in @("get-beginner-setup-plan.ps1", "show-haven-42-menu.ps1", "show-workflow-chooser.ps1")) {
        $content = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/$scriptName") -Raw
        Assert-True -Condition ($content -match "OnboardingGuidance\.psm1") -Message "$scriptName should import the shared onboarding module."
        Assert-True -Condition ($content -match "Write-OnboardingReport") -Message "$scriptName should use shared report output."
        Assert-True -Condition ($content -notmatch "function Get-ScriptCommand") -Message "$scriptName should not redefine platform command rendering."
    }

    $nativeViews = @{
        "get-beginner-setup-plan.shared.sh" = "beginner-plan"
        "show-haven-42-menu.shared.sh" = "agent-menu"
        "show-workflow-chooser.shared.sh" = "workflow-chooser"
    }
    foreach ($entry in $nativeViews.GetEnumerator()) {
        $content = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/$($entry.Key)") -Raw
        Assert-True -Condition ($content -match "onboarding-guidance\.shared\.sh") -Message "$($entry.Key) should delegate to the shared native dispatcher."
        Assert-True -Condition ($content -match [regex]::Escape($entry.Value)) -Message "$($entry.Key) should select $($entry.Value)."
        Assert-True -Condition ($content -notmatch "while \[") -Message "$($entry.Key) should remain a thin wrapper."
    }

    foreach ($functionName in @("Import-OnboardingJson", "Get-OnboardingWorkflow", "Get-OnboardingScriptCommand", "Write-OnboardingReport")) {
        Assert-True -Condition ($module -match [regex]::Escape($functionName)) -Message "Shared onboarding module should expose $functionName."
    }
    foreach ($view in @("beginner-plan", "agent-menu", "workflow-chooser")) {
        Assert-True -Condition ($dispatcher -match [regex]::Escape($view)) -Message "Native onboarding dispatcher should recognize $view."
    }
    Assert-True -Condition (Test-Path -LiteralPath $nativeRendererPath) -Message "Native onboarding renderer should exist."
    Assert-True -Condition ($dispatcher -match "onboarding-guidance\.py") -Message "Native onboarding dispatcher should call the Python renderer."
    Assert-True -Condition ($dispatcher -notmatch "Full native rendering is not available") -Message "Native onboarding dispatcher should not retain the PowerShell-only fallback."
    Assert-True -Condition ($nativeRenderer -match "workflow-chooser") -Message "Native renderer should support the workflow chooser."
}
Invoke-PackTest "agent surface solutions define install configure and test" {
    $solutionsPath = Join-Path $repoRoot "config/agent-surface-solutions.json"
    $matrixPath = Join-Path $repoRoot "config/agent-surface-capabilities.json"
    $registryPath = Join-Path $repoRoot "config/workflows.json"
    $docPath = Join-Path $repoRoot "docs/agent-surface-solutions.md"
    $bundleDocPath = Join-Path $repoRoot "docs/surface-specific-config-bundles.md"
    $promotionGatesPath = Join-Path $repoRoot "docs/agent-surface-promotion-gates.md"
    $menuDocPath = Join-Path $repoRoot "docs/haven-42-menu.md"
    $dashboardDocPath = Join-Path $repoRoot "docs/evidence-dashboard.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $solutionsPath) -Message "Agent surface solution catalog should exist."
    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Agent surface solution docs should exist."
    Assert-True -Condition (Test-Path -LiteralPath $bundleDocPath) -Message "Surface-specific config bundle policy docs should exist."
    Assert-True -Condition (Test-Path -LiteralPath $promotionGatesPath) -Message "Agent surface promotion gates docs should exist."

    $solutions = Get-Content -LiteralPath $solutionsPath -Raw | ConvertFrom-Json
    $matrix = Get-Content -LiteralPath $matrixPath -Raw | ConvertFrom-Json
    $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
    $doc = Get-Content -LiteralPath $docPath -Raw
    $bundleDoc = Get-Content -LiteralPath $bundleDocPath -Raw
    $promotionGates = Get-Content -LiteralPath $promotionGatesPath -Raw
    $menuDoc = Get-Content -LiteralPath $menuDocPath -Raw
    $dashboardDoc = Get-Content -LiteralPath $dashboardDocPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw

    $allowedStatuses = @($solutions.statusLevels)
    $workflowIds = @{}
    foreach ($workflow in $registry.workflows) {
        $workflowIds[$workflow.id] = $true
    }

    Assert-Equal -Actual $solutions.schemaVersion -Expected 1 -Message "Agent surface solution schema version should be stable."
    Assert-True -Condition (@($solutions.requiredActivities) -contains "install") -Message "Solution catalog should require install."
    Assert-True -Condition (@($solutions.requiredActivities) -contains "configure") -Message "Solution catalog should require configure."
    Assert-True -Condition (@($solutions.requiredActivities) -contains "test") -Message "Solution catalog should require test."
    Assert-True -Condition (@($solutions.supportTiers) -notcontains "quarantined") -Message "Solution catalog should not retain a quarantine tier after failed integrations are removed."
    Assert-True -Condition (@($solutions.supportTiers) -notcontains "historical") -Message "Solution catalog should not retain retired integrations as active metadata."
    Assert-True -Condition ($null -ne $solutions.configBundlePolicy) -Message "Solution catalog should define config bundle policy."
    Assert-Equal -Actual $solutions.configBundlePolicy.defaultSurface -Expected "aider" -Message "Aider should be the default generated bundle surface while Continue editor integration is reopened."
    Assert-True -Condition ($solutions.configBundlePolicy.decision -match "only after compatibility evidence") -Message "Config bundle policy should be evidence-gated."
    Assert-True -Condition (@($solutions.configBundlePolicy.evidence) -contains "docs/surface-specific-config-bundles.md") -Message "Config bundle policy should cite policy docs."
    Assert-Equal -Actual @($solutions.surfaces).Count -Expected @($matrix.surfaces).Count -Message "Solution catalog should cover every capability matrix surface."

    foreach ($matrixSurface in @($matrix.surfaces)) {
        Assert-True -Condition (@($solutions.surfaces | Where-Object { $_.id -eq $matrixSurface.id }).Count -eq 1) -Message "Solution catalog should include $($matrixSurface.id)."
    }

    foreach ($surface in @($solutions.surfaces)) {
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.id)) -Message "Solution surface should include id."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.name)) -Message "Solution surface should include name: $($surface.id)"
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.currentValidationLevel)) -Message "Solution surface should include validation level: $($surface.id)"
        Assert-True -Condition ($surface.supportTier -in @($solutions.supportTiers)) -Message "$($surface.id) should use a known support tier."
        Assert-True -Condition ($surface.showInDefaultMenu -is [bool]) -Message "$($surface.id) should explicitly define default-menu visibility."
        Assert-True -Condition ($null -ne $surface.configBundle) -Message "$($surface.id) should define config bundle status."
        Assert-True -Condition ($surface.configBundle.status -in $allowedStatuses) -Message "$($surface.id) config bundle should use a known status."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.configBundle.strategy)) -Message "$($surface.id) config bundle should describe strategy."
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($surface.configBundle.outputKind)) -Message "$($surface.id) config bundle should describe output kind."
        Assert-True -Condition ($surface.configBundle.evidence.Count -gt 0) -Message "$($surface.id) config bundle should include evidence."

        foreach ($evidence in @($surface.configBundle.evidence)) {
            Assert-True -Condition ($evidence -notmatch "^[A-Za-z]:|^/|\\|\.\.|192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|Users|OneDrive|itama|token|secret") -Message "$($surface.id) config bundle evidence should stay sanitized: $evidence"
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $evidence)) -Message "$($surface.id) config bundle evidence should exist: $evidence"
        }

        if ($surface.id -in @("aider", "opencode")) {
            Assert-Equal -Actual $surface.configBundle.status -Expected "supported" -Message "$($surface.id) config bundle should be supported after evidence gates pass."
            Assert-True -Condition ($surface.supportTier -eq "supported" -and $surface.showInDefaultMenu) -Message "$($surface.id) should be visible as supported."
        } elseif ($surface.id -eq "continue") {
            Assert-Equal -Actual $surface.configBundle.status -Expected "retired" -Message "Continue config generation should be retired."
            Assert-True -Condition ($surface.supportTier -eq "candidate" -and -not $surface.showInDefaultMenu) -Message "Continue should remain a hidden contributor candidate."
        } else {
            Assert-True -Condition ($surface.configBundle.status -ne "supported") -Message "$($surface.id) config bundle should not be supported before evidence gates pass."
            Assert-True -Condition (-not $surface.showInDefaultMenu) -Message "$($surface.id) should stay out of the default menu."
        }

        foreach ($activity in @("install", "configure", "test")) {
            $entry = $surface.$activity
            Assert-True -Condition ($null -ne $entry) -Message "$($surface.id) should define $activity solution."
            Assert-True -Condition ($entry.status -in $allowedStatuses) -Message "$($surface.id) $activity should use a known status."
            Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($entry.solution)) -Message "$($surface.id) $activity should describe a solution."
            Assert-True -Condition ($null -ne $entry.workflowIds) -Message "$($surface.id) $activity should include workflowIds."
            Assert-True -Condition ($entry.evidence.Count -gt 0) -Message "$($surface.id) $activity should include evidence."
            Assert-True -Condition ($null -ne $entry.blockedReason) -Message "$($surface.id) $activity should include blockedReason field."

            foreach ($workflowId in @($entry.workflowIds)) {
                Assert-True -Condition $workflowIds.ContainsKey($workflowId) -Message "$($surface.id) $activity should reference known workflow $workflowId."
            }

            foreach ($evidence in @($entry.evidence)) {
                Assert-True -Condition ($evidence -notmatch "^[A-Za-z]:|^/|\\|\.\.|192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|Users|OneDrive|itama|token|secret") -Message "$($surface.id) $activity evidence should stay sanitized: $evidence"
                Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $evidence)) -Message "$($surface.id) $activity evidence should exist: $evidence"
            }

            if ($entry.status -in @("planned", "blocked")) {
                Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($entry.blockedReason)) -Message "$($surface.id) $activity should explain planned or blocked status."
            }
        }
    }

    foreach ($support in @("health", "cleanup", "releaseReadiness", "modelSelection", "evidence")) {
        $entry = $solutions.sharedSupport.$support
        Assert-True -Condition ($null -ne $entry) -Message "Shared support should include $support."
        Assert-True -Condition ($entry.status -in $allowedStatuses) -Message "Shared support $support should use a known status."
        foreach ($workflowId in @($entry.workflowIds)) {
            Assert-True -Condition $workflowIds.ContainsKey($workflowId) -Message "Shared support $support should reference known workflow $workflowId."
        }
    }

    Assert-True -Condition ($doc -match "Install") -Message "Solution docs should mention install."
    Assert-True -Condition ($doc -match "Configure") -Message "Solution docs should mention configure."
    Assert-True -Condition ($doc -match "Test") -Message "Solution docs should mention test."
    Assert-True -Condition ($doc -match "surface-specific-config-bundles\.md") -Message "Solution docs should link config bundle policy."
    Assert-True -Condition ($doc -match "agent-surface-promotion-gates\.md") -Message "Solution docs should link promotion gates."
    Assert-True -Condition ($doc -match "Failed integrations are removed") -Message "Solution docs should explain the narrow removal boundary."
    Assert-True -Condition ($bundleDoc -match "Aider and OpenCode have supported generated local configuration paths" -and $bundleDoc -match "Continue config generation is retired") -Message "Config bundle docs should identify supported generated surfaces and the retired Continue boundary."
    Assert-True -Condition ($bundleDoc -match "Scoped write validation") -Message "Config bundle docs should require write validation before promotion."
    Assert-True -Condition ($promotionGates -match "Install supported") -Message "Promotion gates should define install promotion."
    Assert-True -Condition ($promotionGates -match "Configure supported") -Message "Promotion gates should define configure promotion."
    Assert-True -Condition ($menuDoc -match "docs/agent-surface-solutions.md") -Message "Menu docs should link solution catalog."
    Assert-True -Condition ($dashboardDoc -match "docs/agent-surface-solutions.md") -Message "Evidence dashboard docs should link solution catalog."
    Assert-True -Condition ($engineeringIndex -match "docs/agent-surface-solutions.md") -Message "Engineering index should link solution catalog."
    Assert-True -Condition ($engineeringIndex -match "docs/surface-specific-config-bundles.md") -Message "Engineering index should link config bundle policy."
    Assert-True -Condition ($todo -match "surface-neutral install/configure/test solution catalog") -Message "TODO should track solution catalog completion."
    Assert-True -Condition ($todo -match "\[x\] Decide whether install scripts should generate surface-specific config bundles") -Message "TODO should mark config bundle decision complete."
}
Invoke-PackTest "agent surface adapters plan installs configure and report health safely" {
    $adapterPath = Join-Path $repoRoot "scripts/setup-agent-surface.ps1"
    $sharedPath = Join-Path $repoRoot "scripts/setup-agent-surface.shared.sh"
    $registryPath = Join-Path $repoRoot "config/workflows.json"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "aider-adapter-test-$([guid]::NewGuid())"
    $recommendationPath = Join-Path $tempRoot "recommendation.json"

    try {
        New-Item -ItemType Directory -Force -Path (Join-Path $tempRoot ".git/info") | Out-Null
        "" | Set-Content -LiteralPath (Join-Path $tempRoot ".git/info/exclude")
        @"
{
  "Recommendation": {
    "WriteSafeModel": "qwen3.5:9b",
    "PlanOnlyModel": "devstral-small-2:24b",
    "DeepReviewModel": "qwen3-coder:30b"
  }
}
"@ | Set-Content -LiteralPath $recommendationPath

        $plan = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Plan")
        Assert-Equal -Actual $plan.ExitCode -Expected 0 -Message "Aider adapter plan should succeed."
        Assert-True -Condition ($plan.Output -match "aider-chat==0\.86\.2" -and $plan.Output -match "local-only") -Message "Aider plan should describe the reviewed exact version and config safety."

        $install = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Install", "-InstallMethod", "pipx", "-DryRun")
        Assert-True -Condition ($install.ExitCode -ne 0) -Message "Aider automated installation must fail closed."
        Assert-True -Condition ($install.Output -match "aider-chat==0\.86\.2" -and $install.Output -match "Automated third-party installation is blocked") -Message "Aider install refusal should name the reviewed version and immutable-manifest gate."

        $configure = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Configure", "-TargetRepo", $tempRoot, "-RecommendationPath", $recommendationPath, "-Lane", "PlanOnly", "-OllamaBaseUrl", "http://example.invalid:11434")
        Assert-Equal -Actual $configure.ExitCode -Expected 0 -Message "Aider config generation should succeed."
        $configPath = Join-Path $tempRoot ".aider.conf.local.yml"
        $config = Get-Content -LiteralPath $configPath -Raw
        Assert-True -Condition ($config -match "model: ollama_chat/devstral-small-2:24b") -Message "Aider config should use the requested recommendation lane."
        Assert-True -Condition ($config -match "OLLAMA_API_BASE=http://example\.invalid:11434") -Message "Aider config should contain the explicit local endpoint."
        Assert-True -Condition ($config -match "auto-commits: false" -and $config -match "dirty-commits: false") -Message "Aider config should disable automatic commits."
        Assert-True -Condition (@(Get-Content -LiteralPath (Join-Path $tempRoot ".git/info/exclude")) -contains ".aider.conf.local.yml") -Message "Generated Aider config should be locally excluded from Git."

        $openCodePlan = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Plan", "-Surface", "opencode")
        Assert-Equal -Actual $openCodePlan.ExitCode -Expected 0 -Message "OpenCode adapter plan should succeed."
        Assert-True -Condition ($openCodePlan.Output -match "opencode-ai" -and $openCodePlan.Output -match "local-only") -Message "OpenCode plan should describe its npm install and local config boundary."

        $openCodeInstall = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Install", "-Surface", "opencode", "-DryRun")
        Assert-True -Condition ($openCodeInstall.ExitCode -ne 0) -Message "OpenCode automated installation must fail closed."
        Assert-True -Condition ($openCodeInstall.Output -match "opencode-ai@1\.18\.2" -and $openCodeInstall.Output -match "Automated third-party installation is blocked") -Message "OpenCode install refusal should name the reviewed version and immutable-manifest gate."

        $openCodeConfigure = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Configure", "-Surface", "opencode", "-TargetRepo", $tempRoot, "-RecommendationPath", $recommendationPath, "-Lane", "PlanOnly", "-OllamaBaseUrl", "http://example.invalid:11434")
        Assert-Equal -Actual $openCodeConfigure.ExitCode -Expected 0 -Message "OpenCode config generation should succeed."
        $openCodeConfigPath = Join-Path $tempRoot ".opencode.local.json"
        $openCodeConfig = Get-Content -LiteralPath $openCodeConfigPath -Raw | ConvertFrom-Json
        Assert-Equal -Actual $openCodeConfig.model -Expected "ollama/devstral-small-2:24b" -Message "OpenCode config should use the requested recommendation lane."
        Assert-Equal -Actual $openCodeConfig.provider.ollama.options.baseURL -Expected "http://example.invalid:11434/v1" -Message "OpenCode config should use an OpenAI-compatible Ollama endpoint."
        Assert-True -Condition (@(Get-Content -LiteralPath (Join-Path $tempRoot ".git/info/exclude")) -contains ".opencode.local.json") -Message "Generated OpenCode config should be locally excluded from Git."

        $openCodeHealth = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Health", "-Surface", "opencode", "-TargetRepo", $tempRoot, "-OpenCodeCommand", (Get-Process -Id $PID).Path)
        Assert-Equal -Actual $openCodeHealth.ExitCode -Expected 0 -Message "OpenCode health should pass with an available command and valid local config."
        Assert-True -Condition ($openCodeHealth.Output -match '"Status":\s*"healthy"') -Message "OpenCode health should emit a healthy structured result."

        $health = Invoke-CommandCapture -FilePath $adapterPath -Arguments @("-Action", "Health", "-TargetRepo", $tempRoot, "-AiderCommand", (Get-Process -Id $PID).Path)
        Assert-Equal -Actual $health.ExitCode -Expected 0 -Message "Aider health should pass with an available command and valid local config."
        Assert-True -Condition ($health.Output -match '"Status":\s*"healthy"') -Message "Aider health should emit a healthy structured result."

        $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
        $workflow = @($registry.workflows | Where-Object id -eq "setup-agent-surface")[0]
        Assert-True -Condition ($null -ne $workflow -and $workflow.uiReady) -Message "Aider adapter should be exposed through the UI-ready workflow registry."
        Assert-Equal -Actual $workflow.entryPoints.windows -Expected "scripts/setup-agent-surface.ps1" -Message "Workflow should use the unified Windows adapter."

        $shared = Get-Content -LiteralPath $sharedPath -Raw
        Assert-True -Condition ($shared -notmatch "pwsh") -Message "Native Aider adapter should not require PowerShell."
        Assert-True -Condition ($shared -match '"model": "ollama/" \+ model') -Message "Native adapter should generate OpenCode's native Ollama provider config."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "capability registry and deterministic routing enforce policy boundaries" {
    $registryPath = Join-Path $repoRoot "config/capabilities.json"
    $artifactPath = Join-Path $repoRoot "config/typed-artifact-contract.json"
    $resolverPath = Join-Path $repoRoot "scripts/resolve-capability.ps1"
    $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
    $artifactContract = Get-Content -LiteralPath $artifactPath -Raw | ConvertFrom-Json

    Assert-Equal -Actual $registry.schemaVersion -Expected 1 -Message "Capability registry schema should be version 1."
    Assert-Equal -Actual $artifactContract.schemaVersion -Expected 1 -Message "Typed artifact schema should be version 1."
    Assert-Equal -Actual @($registry.capabilities).Count -Expected 6 -Message "Initial registry should define six top-level capabilities."
    Assert-Equal -Actual @($registry.capabilities.id | Sort-Object -Unique).Count -Expected @($registry.capabilities).Count -Message "Capability ids should be unique."
    $artifactIds = @($artifactContract.artifactTypes.id)
    $availabilityStates = @($registry.availabilityStates)
    foreach ($capability in @($registry.capabilities)) {
        Assert-True -Condition ($availabilityStates -contains $capability.availability.state) -Message "Capability availability should use a declared state: $($capability.id)"
        foreach ($artifactType in @($capability.outputArtifactTypes)) {
            Assert-True -Condition ($artifactIds -contains $artifactType) -Message "Capability should reference a declared artifact type: $($capability.id)/$artifactType"
        }
        foreach ($policyField in @("readsRepository", "writesFiles", "networkAccess", "downloadsModels", "externalProvider", "requiresApproval")) {
            Assert-True -Condition ($null -ne $capability.policy.$policyField) -Message "Capability should disclose policy field $policyField`: $($capability.id)"
        }
    }
    Assert-True -Condition (@($registry.capabilities | Where-Object { $_.id -eq "general.chat" -and $_.availability.state -eq "configuration-required" }).Count -eq 1) -Message "Chat should remain configuration-required before provider promotion."
    Assert-True -Condition (@($registry.capabilities | Where-Object { $_.id -eq "media.image.create" -and $_.availability.state -eq "configuration-required" }).Count -eq 1) -Message "Image creation should remain configuration-required before provider promotion."
    Assert-True -Condition (@($registry.capabilities | Where-Object { $_.id -eq "engineering.software-work" -and $_.workflowSource -eq "config/workflows.json" }).Count -eq 1) -Message "Software work should preserve the engineering workflow source of truth."

    $chat = (Invoke-CommandCapture -FilePath $resolverPath -Arguments @("-Text", "I want to chat with AI", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $chat.Status -Expected "selected" -Message "Chat phrase should resolve deterministically."
    Assert-Equal -Actual $chat.Selected.Id -Expected "general.chat" -Message "Chat phrase should select general.chat."
    Assert-Equal -Actual $chat.InvocationAllowed -Expected $false -Message "Routing must never auto-invoke a capability."

    $software = (Invoke-CommandCapture -FilePath $resolverPath -Arguments @("-Text", "please review code", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $software.Selected.Id -Expected "engineering.software-work" -Message "Software phrase should route to engineering workflows."
    Assert-Equal -Actual $software.Selected.Availability.state -Expected "available" -Message "Engineering routing foundation should be available."

    $ambiguous = (Invoke-CommandCapture -FilePath $resolverPath -Arguments @("-Text", "write code", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $ambiguous.Status -Expected "needs-clarification" -Message "Ambiguous wording should require clarification."
    Assert-Equal -Actual @($ambiguous.Candidates).Count -Expected 2 -Message "Ambiguous write/code input should retain both candidates."

    $unmatched = (Invoke-CommandCapture -FilePath $resolverPath -Arguments @("-Text", "do something unusual", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $unmatched.Status -Expected "unmatched" -Message "Unknown intent should return the deterministic fallback."
    Assert-Equal -Actual $unmatched.InvocationAllowed -Expected $false -Message "Unmatched intent must not invoke anything."
}

Invoke-PackTest "general AI sessions are repository optional and dry-run first" {
    $scriptPath = Join-Path $repoRoot "scripts/start-ai-session.ps1"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "general-ai-session-test-$([guid]::NewGuid())"
    try {
        $menu = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-List", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $menu.Kind -Expected "capability-menu" -Message "First-run output should be a capability menu."
        Assert-Equal -Actual @($menu.Items).Count -Expected 6 -Message "Menu should expose every top-level capability."
        Assert-True -Condition (@($menu.Items | Where-Object { $_.Id -eq "general.chat" -and $_.Availability -eq "configuration-required" }).Count -eq 1) -Message "Menu should disclose unavailable chat configuration."

        $plan = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-CapabilityId", "general.chat", "-WorkspaceRoot", $tempRoot, "-SessionId", "dry-run-session", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $plan.Status -Expected "planned" -Message "Session command should be dry-run first."
        Assert-Equal -Actual $plan.WorkspaceCreated -Expected $false -Message "Dry-run should not create a workspace."
        Assert-Equal -Actual $plan.CapabilityInvoked -Expected $false -Message "Session planning should not invoke a provider."
        Assert-True -Condition (-not (Test-Path -LiteralPath $plan.SessionPath)) -Message "Dry-run session path should remain absent."
        Assert-Equal -Actual $plan.Disclosures.ArtifactPathDisclosedBeforeWrite -Expected $true -Message "Plan should disclose artifact paths before a write."

        $created = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Text", "summarize a document", "-WorkspaceRoot", $tempRoot, "-SessionId", "created-session", "-Apply", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $created.Status -Expected "created" -Message "Explicit apply should create the session workspace."
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $created.SessionPath "session.json") -PathType Leaf) -Message "Created session should contain local metadata."
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $created.SessionPath "artifacts") -PathType Container) -Message "Created session should contain an artifact directory."
        $metadataText = Get-Content -LiteralPath (Join-Path $created.SessionPath "session.json") -Raw
        $metadata = $metadataText | ConvertFrom-Json
        Assert-Equal -Actual $metadata.capabilityId -Expected "content.summarize" -Message "Metadata should record the selected capability."
        Assert-True -Condition ($metadataText -notmatch "summarize a document") -Message "Session metadata should not retain the user prompt."

        $ambiguous = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Text", "write code", "-WorkspaceRoot", $tempRoot, "-SessionId", "ambiguous-session", "-Apply", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $ambiguous.Status -Expected "needs-clarification" -Message "Ambiguous input should not create a session."
        Assert-Equal -Actual $ambiguous.WorkspaceCreated -Expected $false -Message "Ambiguous input should not write a workspace."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRoot "ambiguous-session"))) -Message "Ambiguous session folder should stay absent."

        $insideRepo = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-CapabilityId", "general.chat", "-WorkspaceRoot", (Join-Path $repoRoot "local-session"), "-SessionId", "blocked", "-AsJson")
        Assert-True -Condition ($insideRepo.ExitCode -ne 0) -Message "Session workspaces inside the pack repository should be rejected."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "local text capabilities are session bound and typed" {
    $sessionScript = Join-Path $repoRoot "scripts/start-ai-session.ps1"
    $providerScript = Join-Path $repoRoot "scripts/invoke-local-text-capability.ps1"
    $fixturePath = Join-Path $repoRoot "examples/fixtures/ollama-chat-response.json"
    $openAiFixturePath = Join-Path $repoRoot "examples/fixtures/openai-chat-response.json"
    $providerRegistry = Get-Content -LiteralPath (Join-Path $repoRoot "config/providers.json") -Raw | ConvertFrom-Json
    $artifactContract = Get-Content -LiteralPath (Join-Path $repoRoot "config/typed-artifact-contract.json") -Raw | ConvertFrom-Json
    $tempRoot = Join-Path ([IO.Path]::GetTempPath()) "local-text-capability-test-$([guid]::NewGuid())"
    try {
        Assert-True -Condition (@($providerRegistry.providers | Where-Object { $_.id -eq "ollama.local-text" -and $_.validationStatus -eq "live-validated" }).Count -eq 1) -Message "Local text adapter should retain bounded live validation status."
        foreach ($capabilityId in @("general.chat", "content.write", "content.summarize")) {
            Assert-True -Condition (@($providerRegistry.providers[0].capabilityIds) -contains $capabilityId) -Message "Provider registry should map $capabilityId."
            $sessionId = $capabilityId -replace '\.', '-'
            $sessionResult = Invoke-CommandCapture -FilePath $sessionScript -Arguments @("-CapabilityId", $capabilityId, "-WorkspaceRoot", $tempRoot, "-SessionId", $sessionId, "-Apply", "-AsJson")
            Assert-Equal -Actual $sessionResult.ExitCode -Expected 0 -Message "Session setup should succeed for $capabilityId."
        }

        $chatSession = Join-Path $tempRoot "general-chat"
        $plan = (Invoke-CommandCapture -FilePath $providerScript -Arguments @("-CapabilityId", "general.chat", "-Prompt", "private prompt marker", "-Model", "fixture-model", "-SessionPath", $chatSession, "-ArtifactName", "chat.json", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $plan.Status -Expected "planned" -Message "Provider should be dry-run first."
        Assert-Equal -Actual $plan.NetworkUsed -Expected $false -Message "Provider dry-run should not use a network."
        Assert-Equal -Actual $plan.ArtifactWritten -Expected $false -Message "Provider dry-run should not write an artifact."
        Assert-True -Condition (-not (Test-Path -LiteralPath $plan.ArtifactPath)) -Message "Dry-run artifact should stay absent."

        $chat = (Invoke-CommandCapture -FilePath $providerScript -Arguments @("-CapabilityId", "general.chat", "-Prompt", "private prompt marker", "-Model", "fixture-model", "-SessionPath", $chatSession, "-ArtifactName", "chat.json", "-ResponseFixturePath", $fixturePath, "-Execute", "-Apply", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $chat.Status -Expected "succeeded" -Message "Fixture-backed chat should succeed."
        Assert-Equal -Actual $chat.Artifact.artifactType -Expected "chat-message" -Message "Chat should emit a chat-message artifact."
        Assert-Equal -Actual $chat.NetworkUsed -Expected $false -Message "Fixture validation should not claim network use."
        Assert-Equal -Actual $chat.RepositoryRead -Expected $false -Message "General chat should not read a repository."
        $artifactText = Get-Content -LiteralPath $chat.ArtifactPath -Raw
        $artifact = $artifactText | ConvertFrom-Json
        foreach ($field in @($artifactContract.requiredEnvelopeFields)) {
            Assert-True -Condition ($null -ne $artifact.$field) -Message "Persisted artifact should include $field."
        }
        Assert-True -Condition ($artifactText -notmatch "private prompt marker|127\.0\.0\.1|11434") -Message "Artifact should omit prompt and endpoint values."

        $writeSession = Join-Path $tempRoot "content-write"
        $writing = (Invoke-CommandCapture -FilePath $providerScript -Arguments @("-CapabilityId", "content.write", "-Prompt", "draft content", "-Model", "fixture-model", "-SessionPath", $writeSession, "-ResponseFixturePath", $fixturePath, "-Execute", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $writing.Artifact.artifactType -Expected "markdown-document" -Message "Writing should emit a Markdown document artifact."
        Assert-Equal -Actual $writing.ArtifactWritten -Expected $false -Message "Execute without apply should not persist output."

        $llama = (Invoke-CommandCapture -FilePath $providerScript -Arguments @("-CapabilityId", "content.write", "-Prompt", "draft locally", "-Model", "example-text-model", "-SessionPath", $writeSession, "-ProviderId", "llamacpp.local-text", "-EngineId", "llama.cpp", "-BackendId", "hip", "-HardwareProfile", "windows-x64-amd-rx7800xt-16gb", "-ResponseFixturePath", $openAiFixturePath, "-Execute", "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $llama.ProviderId -Expected "llamacpp.local-text" -Message "OpenAI-compatible execution should retain the selected provider."
        Assert-Equal -Actual $llama.Protocol -Expected "openai-chat-completions" -Message "llama.cpp should use the OpenAI-compatible chat contract."
        Assert-Equal -Actual $llama.RuntimeSelection.admission -Expected "validated-exact-profile" -Message "Runtime selection should disclose exact-profile admission."
        Assert-Equal -Actual $llama.Artifact.content.body -Expected "Fixture provider response." -Message "OpenAI-compatible responses should produce the same typed artifact."
        $blocked = Invoke-CommandCapture -FilePath $providerScript -Arguments @("-CapabilityId", "content.write", "-Prompt", "draft locally", "-Model", "example-text-model", "-SessionPath", $writeSession, "-ProviderId", "llamacpp.local-text", "-EngineId", "llama.cpp", "-BackendId", "vulkan", "-HardwareProfile", "windows-x64-amd-rx7800xt-16gb", "-ResponseFixturePath", $openAiFixturePath, "-Execute", "-AsJson")
        Assert-True -Condition ($blocked.ExitCode -ne 0) -Message "A non-admitted engine/backend/profile combination must fail closed."

        $mismatch = Invoke-CommandCapture -FilePath $providerScript -Arguments @("-CapabilityId", "content.summarize", "-Prompt", "summarize", "-Model", "fixture-model", "-SessionPath", $chatSession, "-ResponseFixturePath", $fixturePath, "-Execute", "-AsJson")
        Assert-True -Condition ($mismatch.ExitCode -ne 0) -Message "Provider should reject a capability/session mismatch."
        $overwrite = Invoke-CommandCapture -FilePath $providerScript -Arguments @("-CapabilityId", "general.chat", "-Prompt", "again", "-Model", "fixture-model", "-SessionPath", $chatSession, "-ArtifactName", "chat.json", "-ResponseFixturePath", $fixturePath, "-Execute", "-Apply", "-AsJson")
        Assert-True -Condition ($overwrite.ExitCode -ne 0) -Message "Provider should refuse to overwrite an artifact."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "provider discovery and engineering routing preserve policy boundaries" {
    $discoveryPath = Join-Path $repoRoot "scripts/discover-capability-availability.ps1"
    $routePath = Join-Path $repoRoot "scripts/resolve-engineering-route.ps1"
    $fixturePath = Join-Path $repoRoot "examples/fixtures/ollama-tags-response.json"
    $openAiFixturePath = Join-Path $repoRoot "examples/fixtures/openai-models-response.json"
    $routeRegistry = Get-Content -LiteralPath (Join-Path $repoRoot "config/engineering-routes.json") -Raw | ConvertFrom-Json
    $workflowRegistry = Get-Content -LiteralPath (Join-Path $repoRoot "config/workflows.json") -Raw | ConvertFrom-Json
    $workflowIds = @($workflowRegistry.workflows.id)

    foreach ($route in @($routeRegistry.routes)) {
        Assert-True -Condition ($route.capabilityId -in @("engineering.software-work", "setup.local-ai")) -Message "Engineering routes should stay in engineering or local-AI capability domains."
        foreach ($workflowId in @($route.workflowIds)) {
            Assert-True -Condition ($workflowIds -contains $workflowId) -Message "Route should reference an existing workflow: $workflowId"
        }
    }

    $offline = (Invoke-CommandCapture -FilePath $discoveryPath -Arguments @("-CapabilityId", "general.chat", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $offline.ProbeUsed -Expected $false -Message "Provider discovery should be offline by default."
    Assert-Equal -Actual $offline.CapabilityInvoked -Expected $false -Message "Provider discovery should never invoke a capability."
    Assert-Equal -Actual $offline.Items[0].EffectiveAvailability -Expected "configuration-required" -Message "Unprobed runtime provider should require configuration."

    $probeOutput = (Invoke-CommandCapture -FilePath $discoveryPath -Arguments @("-CapabilityId", "general.chat", "-Probe", "-Model", "example-text-model:latest", "-OllamaBaseUrl", "http://private-runtime.invalid:11434", "-ResponseFixturePath", $fixturePath, "-AsJson")).Output
    $probe = $probeOutput | ConvertFrom-Json
    Assert-Equal -Actual $probe.Probe.status -Expected "available" -Message "Fixture probe should find the explicit installed model."
    Assert-Equal -Actual $probe.Probe.source -Expected "validation-fixture" -Message "Fixture probe should disclose its source."
    Assert-Equal -Actual $probe.EndpointPersisted -Expected $false -Message "Discovery should never persist provider endpoints."
    Assert-True -Condition ($probeOutput -notmatch "private-runtime|11434") -Message "Discovery output should omit runtime endpoint values."

    $llamaProbe = (Invoke-CommandCapture -FilePath $discoveryPath -Arguments @("-CapabilityId", "general.chat", "-ProviderId", "llamacpp.local-text", "-Probe", "-Model", "example-text-model", "-EngineId", "llama.cpp", "-BackendId", "cuda", "-HardwareProfile", "linux-x64-nvidia-rtx5000-16gb", "-RuntimeBaseUrl", "http://private-runtime.invalid:8080", "-ResponseFixturePath", $openAiFixturePath, "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $llamaProbe.Probe.status -Expected "available" -Message "OpenAI-compatible model discovery should find the explicit model."
    Assert-Equal -Actual $llamaProbe.Probe.runtimeSelection.admission -Expected "validated-exact-profile" -Message "Discovery should disclose exact-profile admission."
    $blockedProbe = Invoke-CommandCapture -FilePath $discoveryPath -Arguments @("-CapabilityId", "general.chat", "-ProviderId", "llamacpp.local-text", "-Probe", "-Model", "example-text-model", "-EngineId", "llama.cpp", "-BackendId", "sycl", "-HardwareProfile", "linux-x64-intel", "-ResponseFixturePath", $openAiFixturePath, "-AsJson")
    Assert-True -Condition ($blockedProbe.ExitCode -ne 0) -Message "Parked hardware profiles must not become selectable through discovery."

    $route = (Invoke-CommandCapture -FilePath $routePath -Arguments @("-Text", "please review code", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $route.Status -Expected "selected" -Message "Review intent should select one engineering route."
    Assert-Equal -Actual $route.SelectedRouteId -Expected "engineering.review" -Message "Review intent should select the review plan."
    Assert-Equal -Actual $route.InvocationAllowed -Expected $false -Message "Route selection must never invoke workflows."
    Assert-True -Condition (@($route.Steps | Where-Object WorkflowId -eq "verify-runtime-output").Count -eq 1) -Message "Review plan should preserve output verification."
    Assert-True -Condition (@($route.Steps | Where-Object SafetyLevel -ne "read-only").Count -gt 0) -Message "Route should preserve workflow safety levels instead of flattening them."
}

Invoke-PackTest "optional LLM routing is advisory and registry gated" {
    Import-Module (Join-Path $PSScriptRoot "CommandResolution.psm1") -Force
    $python = Resolve-Python3Command
    $systemOneOutput = @(& $python.Source (Join-Path $PSScriptRoot "test-systemone-advisory.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "System One boundary tests must pass: $($systemOneOutput -join ' ')"
    $systemOnePlan = (Invoke-CommandCapture -FilePath (Join-Path $PSScriptRoot "suggest-capability-route.ps1") -Arguments @("-Text", "private routing text", "-Model", "fixture:9b", "-Provider", "systemone", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $systemOnePlan.Status -Expected "planned" -Message "System One must remain opt-in."
    Assert-Equal -Actual $systemOnePlan.InvocationAllowed -Expected $false -Message "System One must not authorize execution."
    $scriptPath = Join-Path $repoRoot "scripts/suggest-capability-route.ps1"
    $fixturePath = Join-Path $repoRoot "examples/fixtures/ollama-capability-route-response.json"
    $invalidFixturePath = Join-Path $repoRoot "examples/fixtures/ollama-invalid-capability-route-response.json"

    $plan = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Text", "private routing text", "-Model", "fixture-model", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $plan.Status -Expected "planned" -Message "Optional LLM routing should be dry-run first."
    Assert-Equal -Actual $plan.InvocationAllowed -Expected $false -Message "A routing plan must never invoke a capability."

    $raw = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Text", "private routing text", "-Model", "fixture-model", "-OllamaBaseUrl", "http://private-runtime.invalid:11434", "-ResponseFixturePath", $fixturePath, "-Execute", "-AsJson")).Output
    $valid = $raw | ConvertFrom-Json
    Assert-Equal -Actual $valid.Status -Expected "suggested" -Message "A registered fixture suggestion should pass the registry gate."
    Assert-Equal -Actual $valid.Selected.Id -Expected "content.summarize" -Message "The fixture should suggest summarization."
    Assert-Equal -Actual $valid.RegistryValidated -Expected $true -Message "The suggestion should be validated against the registry."
    Assert-Equal -Actual $valid.ExecutionEligible -Expected $false -Message "Configuration-required availability should block execution eligibility."
    Assert-Equal -Actual $valid.InvocationAllowed -Expected $false -Message "A valid suggestion must still not invoke a capability."
    Assert-Equal -Actual $valid.PromptPersisted -Expected $false -Message "Routing text should not be persisted."
    Assert-True -Condition ($raw -notmatch "private routing text|private-runtime|11434") -Message "Router output should omit prompt and endpoint values."

    $invalid = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Text", "do something", "-Model", "fixture-model", "-ResponseFixturePath", $invalidFixturePath, "-Execute", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $invalid.Status -Expected "rejected" -Message "An unregistered capability suggestion should be rejected."
    Assert-Equal -Actual $invalid.RegistryValidated -Expected $false -Message "Unknown IDs must fail registry validation."
    Assert-Equal -Actual $invalid.InvocationAllowed -Expected $false -Message "Rejected suggestions must not invoke anything."
}

Invoke-PackTest "local image capability is session bound typed and evidence gated" {
    $sessionScript = Join-Path $repoRoot "scripts/start-ai-session.ps1"
    $providerScript = Join-Path $repoRoot "scripts/invoke-local-image-capability.ps1"
    $fixturePath = Join-Path $repoRoot "examples/fixtures/comfyui-image-response.json"
    $providerRegistry = Get-Content -LiteralPath (Join-Path $repoRoot "config/providers.json") -Raw | ConvertFrom-Json
    $tempRoot = Join-Path ([IO.Path]::GetTempPath()) "local-image-capability-test-$([guid]::NewGuid())"
    try {
        Assert-True -Condition (@($providerRegistry.providers | Where-Object { $_.id -eq "comfyui.local-image" -and $_.validationStatus -eq "live-validated" -and $_.capabilityIds -contains "media.image.create" }).Count -eq 1) -Message "ComfyUI image adapter should retain bounded live validation status."
        $session = Invoke-CommandCapture -FilePath $sessionScript -Arguments @("-CapabilityId", "media.image.create", "-WorkspaceRoot", $tempRoot, "-SessionId", "image", "-Apply", "-AsJson")
        Assert-Equal -Actual $session.ExitCode -Expected 0 -Message "Image session setup should succeed."
        $sessionPath = Join-Path $tempRoot "image"
        $plan = (Invoke-CommandCapture -FilePath $providerScript -Arguments @("-Prompt", "private image marker", "-Model", "fixture.safetensors", "-SessionPath", $sessionPath, "-AsJson")).Output | ConvertFrom-Json
        Assert-Equal -Actual $plan.Status -Expected "planned" -Message "Image adapter should be dry-run first."
        Assert-Equal -Actual $plan.NetworkUsed -Expected $false -Message "Image dry run should not use a network."
        Assert-Equal -Actual $plan.ImageWritten -Expected $false -Message "Image dry run should not write files."

        $raw = (Invoke-CommandCapture -FilePath $providerScript -Arguments @("-Prompt", "private image marker", "-Model", "fixture.safetensors", "-SessionPath", $sessionPath, "-ComfyUiBaseUrl", "http://private-runtime.invalid:8188", "-ResponseFixturePath", $fixturePath, "-ImageName", "fixture.png", "-ArtifactName", "fixture.json", "-Execute", "-Apply", "-AsJson")).Output
        $result = $raw | ConvertFrom-Json
        Assert-Equal -Actual $result.Status -Expected "succeeded" -Message "Fixture-backed image generation should succeed."
        Assert-Equal -Actual $result.Artifact.artifactType -Expected "image" -Message "Image adapter should emit an image artifact."
        Assert-Equal -Actual $result.Artifact.content.width -Expected 1 -Message "Fixture PNG width should be parsed."
        Assert-Equal -Actual $result.Artifact.content.height -Expected 1 -Message "Fixture PNG height should be parsed."
        Assert-Equal -Actual $result.Artifact.policy.providerRetainedOutput -Expected $false -Message "Fixture should not claim provider retention."
        Assert-True -Condition ((Test-Path -LiteralPath $result.ImagePath) -and (Test-Path -LiteralPath $result.ArtifactPath)) -Message "Approved fixture execution should write typed files."
        $artifactText = Get-Content -LiteralPath $result.ArtifactPath -Raw
        Assert-True -Condition ($raw -notmatch "private image marker|private-runtime\.invalid|http://private-runtime\.invalid:8188") -Message "Image result should omit prompt and endpoint values."
        Assert-True -Condition ($artifactText -notmatch "private image marker|private-runtime\.invalid|http://private-runtime\.invalid:8188") -Message "Persisted image artifact should omit prompt and endpoint values."

        $mismatchRoot = Join-Path $tempRoot "chat"
        Invoke-CommandCapture -FilePath $sessionScript -Arguments @("-CapabilityId", "general.chat", "-WorkspaceRoot", $tempRoot, "-SessionId", "chat", "-Apply", "-AsJson") | Out-Null
        $mismatch = Invoke-CommandCapture -FilePath $providerScript -Arguments @("-Prompt", "image", "-Model", "fixture.safetensors", "-SessionPath", $mismatchRoot, "-ResponseFixturePath", $fixturePath, "-Execute", "-AsJson")
        Assert-True -Condition ($mismatch.ExitCode -ne 0) -Message "Image adapter should reject a capability/session mismatch."
        $overwrite = Invoke-CommandCapture -FilePath $providerScript -Arguments @("-Prompt", "image", "-Model", "fixture.safetensors", "-SessionPath", $sessionPath, "-ResponseFixturePath", $fixturePath, "-ImageName", "fixture.png", "-ArtifactName", "fixture.json", "-Execute", "-Apply", "-AsJson")
        Assert-True -Condition ($overwrite.ExitCode -ne 0) -Message "Image adapter should refuse to overwrite approved artifacts."
    } finally { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue }
}

Invoke-PackTest "solution architecture review tracks milestone gaps" {
    $docPath = Join-Path $repoRoot "docs/solution-architecture-review.md"
    $uiDocPath = Join-Path $repoRoot "docs/unified-starter-toolkit-ui.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $todoPath = Join-Path $repoRoot "TODO.md"
    $roadmapPath = Join-Path $repoRoot "ROADMAP.md"
    $projectPath = Join-Path $repoRoot "PROJECT.md"
    $brandingPath = Join-Path $repoRoot "BRANDING.md"
    $configPath = Join-Path $repoRoot ".continue/config.yaml"

    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Solution architecture review doc should exist."
    Assert-True -Condition (Test-Path -LiteralPath $uiDocPath) -Message "Unified starter toolkit UI design doc should exist."

    $doc = Get-Content -LiteralPath $docPath -Raw
    $uiDoc = Get-Content -LiteralPath $uiDocPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw
    $roadmap = Get-Content -LiteralPath $roadmapPath -Raw
    $project = Get-Content -LiteralPath $projectPath -Raw
    $branding = Get-Content -LiteralPath $brandingPath -Raw
    $continueConfig = Get-Content -LiteralPath $configPath -Raw

    Assert-True -Condition ($doc -match "Review Standard") -Message "Solution architecture review should define review standard."
    Assert-True -Condition ($doc -match "Previous Chat Interpretation") -Message "Solution architecture review should preserve stricter prior chat interpretation."
    Assert-True -Condition ($doc -match "documentation, scaffolding, or a candidate path") -Message "Solution architecture review should not treat scaffolding alone as complete."
    Assert-True -Condition ($doc -match "comparable `Install`, `Configure`, and `Test` coverage") -Message "Solution architecture review should require install/configure/test parity for agent surface milestones."
    Assert-True -Condition ($doc -match "Generated sample repositories can satisfy validation coverage") -Message "Solution architecture review should document generated-sample validation acceptance."
    Assert-True -Condition ($doc -match "Hosted GitHub Actions status must be checked") -Message "Solution architecture review should require hosted CI status checks after pushes."
    Assert-True -Condition ($doc -match "Milestone Audit") -Message "Solution architecture review should include milestone audit."
    foreach ($milestone in @("1: Minimum Usable Pack", "17: Agent Surface Compatibility Validation", "18: Language Rule Packs", "19: Installer Profiles", "20: Hardware-Aware Model", "21: General-Purpose AI Assistant", "22: Unified Product UI", "23: Native Local Image Generation", "24: Local Music And Audio Generation", "25: Local Video Generation", "26: Hardware-Adaptive Model Quantization")) {
        Assert-True -Condition ($doc -match [regex]::Escape($milestone)) -Message "Solution architecture review should cover milestone $milestone."
    }
    Assert-True -Condition ($doc -match "21: General-Purpose AI Assistant And Intent Routing \| Complete \| Complete for the promoted provider set") -Message "Solution audit should keep completed Milestone 21 aligned with the roadmap."
    Assert-True -Condition ($doc -match "22: Unified Product UI And Task Composition \| In progress; local tools runnable \| Accessible local web text tools, registered software planning, promoted Linux image flow, hardened portable development packaging, structural trust/execution admission, offline installer/update simulation, and inactive post-quantum migration planning implemented") -Message "Solution audit should report the admitted local-web and portable development scope without broadening workflow execution, real machine effects, signing, or optional desktop runtime claims."
    Assert-True -Condition ($doc -match "Real cryptographic verification, PQC profile selection/activation, token issuance/acceptance, workflow execution, executable composition, persistence, real machine effects, remote UI access, signing, and optional Tauri packaging remain open") -Message "Solution audit should keep cryptographic trust, PQC activation, token acceptance, execution, machine effects, signing, and Tauri explicitly unadmitted."
    Assert-True -Condition ($doc -notmatch "21: General-Purpose AI Assistant And Intent Routing \| Planned" -and $doc -notmatch "22: Unified Product UI And Task Composition \| Planned") -Message "Solution audit must not retain stale Milestone 21 or 22 status."
    Assert-True -Condition ($roadmap -match "Milestones 1.+21 \| Complete" -and $roadmap -match "Milestone 22 \| Active") -Message "Roadmap should summarize the current Milestone 21 and 22 status in plain language."
    Assert-True -Condition ($doc -match "Input-Dependent Decisions") -Message "Solution architecture review should list input-dependent decisions."
    Assert-True -Condition ($doc -match "new integration proposal") -Message "Solution architecture review should require removed surfaces to restart through promotion gates."
    Assert-True -Condition ($doc -match "Complete for positioning and support-tier governance") -Message "Solution architecture review should classify Milestone 14 accurately."
    Assert-True -Condition ($doc -match "Complete for the promoted supported-surface set") -Message "Solution architecture review should classify supported-surface Milestones 17 and 19 accurately."
    Assert-True -Condition ($doc -match "OpenHands is a candidate with a defined isolation boundary") -Message "Solution architecture review should keep OpenHands candidate scope visible."
    Assert-True -Condition ($doc -match "Candidate surfaces are excluded from supported parity") -Message "Solution architecture review should define Milestone 19 parity boundaries."
    Assert-True -Condition ($doc -match "Complete for the workflow-foundation scope") -Message "Solution architecture review should close Milestone 20 at its foundation boundary."
    Assert-True -Condition ($doc -match "EMPTY_MODEL_OUTPUT") -Message "Solution architecture review should track language validation failure signals."
    Assert-True -Condition ($doc -match "automated status-consistency checks") -Message "Solution architecture review should require future status drift prevention."
    Assert-True -Condition ($uiDoc -match "Evidence States") -Message "Unified UI design should define evidence states."
    foreach ($state in @("tested-passed", "tested-partial", "failed", "recommended-only", "blocked")) {
        Assert-True -Condition ($uiDoc -match [regex]::Escape($state)) -Message "Unified UI design should include evidence state $state."
    }
    Assert-True -Condition ($uiDoc -match "config/workflows\.json") -Message "Unified UI design should use workflow registry as source of truth."
    Assert-True -Condition ($uiDoc -match "scripts/invoke-workflow") -Message "Unified UI design should use workflow dispatcher boundary."
    Assert-True -Condition ($uiDoc -match "local-first") -Message "Unified UI design should preserve local-first boundary."
    Assert-True -Condition ($uiDoc -match "minimum trusted PyInstaller launcher/service") -Message "Unified UI design should record the active browser/PyInstaller boundary."
    Assert-True -Condition ($uiDoc -match "Tauri 2.*unadmitted") -Message "Unified UI design should keep Tauri/Rust unadmitted."
    Assert-True -Condition ($uiDoc -match "must not expose arbitrary shell execution") -Message "Unified UI design should reject an arbitrary shell bridge."
    Assert-True -Condition ($uiDoc -match "headless Linux") -Message "Unified UI design should keep headless loopback mode separately scoped."
    Assert-True -Condition ($uiDoc -match "Use Microsoft Artifact Signing for an exact, owner-approved Windows candidate") -Message "Unified UI design should preserve the admitted, approval-gated Windows signing path."
    Assert-True -Condition ($uiDoc -match "Defer Apple Developer Program enrollment") -Message "Unified UI design should defer Apple enrollment until the public beta gate."
    Assert-True -Condition ($roadmap -match "Milestone 22 \| Active") -Message "Roadmap should mark Milestone 22 active."
    Assert-True -Condition ($todo -match "\[x\] Select and document the shared browser UI") -Message "TODO should mark the browser/PyInstaller runtime selection complete."
    Assert-True -Condition ($engineeringIndex -match "docs/solution-architecture-review\.md") -Message "Engineering index should link solution architecture review."
    Assert-True -Condition ($engineeringIndex -match "docs/unified-starter-toolkit-ui\.md") -Message "Engineering index should link unified UI design."
    Assert-True -Condition ($readme -match "(?m)^# Haven 42\r?$") -Message "README should use the Haven 42 product name."
    Assert-True -Condition ($readme -match "Your private, local AI station") -Message "README should use the Haven 42 tagline."
    Assert-True -Condition ($project -match "(?ms)## Name\s+Haven 42") -Message "Project identity should use Haven 42."
    Assert-True -Condition ($continueConfig -match "(?m)^name: Haven 42\r?$") -Message "Continue config should use Haven 42."
    Assert-True -Condition ($branding -match "Product Identity Policy") -Message "Branding policy should define the Haven 42-only identity standard."
    Assert-True -Condition ($branding -match 'Canonical repository: `hysel/haven-42`') -Message "Branding policy should record the canonical repository."
    Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot "docs/haven-42-menu.md")) -Message "Haven 42 menu doc should exist."
    Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $repoRoot "docs/agent-pack-menu.md"))) -Message "Old agent-pack menu doc should be removed."
    Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot "scripts/show-haven-42-menu.ps1")) -Message "Haven 42 menu script should exist."
    Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $repoRoot "scripts/show-agent-pack-menu.ps1"))) -Message "Old agent-pack menu script should be removed."
    Assert-True -Condition ((Get-Content -LiteralPath (Join-Path $repoRoot "scripts/build-release-package.ps1") -Raw) -match 'haven-42-\$packVersion') -Message "Release artifacts should use the Haven 42 prefix."
    Assert-True -Condition ((Get-Content -LiteralPath (Join-Path $repoRoot "scripts/install-continue-pack.shared.sh") -Raw) -match "haven-42/assets") -Message "Shared asset defaults should use Haven 42."
    Assert-True -Condition ((Get-Content -LiteralPath (Join-Path $repoRoot "scripts/bootstrap-macos-agent-host.sh") -Raw) -match "\.haven-42-mlx") -Message "Managed MLX path should use Haven 42."
    $legacyIdentity = @(& git -C $repoRoot grep -n -I -i -E 'engineering[ -]+agent[ -]+pack|local[ _-]+engineering[ _-]+agent[ _-]+pack' 2>$null)
    Assert-Equal -Actual $legacyIdentity.Count -Expected 0 -Message "Tracked files must not retain the former product identity or slug."
    $idePackageReadme = Get-Content -LiteralPath (Join-Path $repoRoot "packages/local-llm-ide/README.md") -Raw
    Assert-True -Condition ($readme -match "application for private AI chat, writing, and summarization") -Message "README should explain the app in plain language."
    Assert-True -Condition ($readme -match "Aider and OpenCode configuration is developed separately in the optional") -Message "README should keep supported coding tools outside the everyday app flow."
    Assert-True -Condition ($readme -match "Continue is a\s+legacy, evidence-only integration") -Message "README should identify Continue as legacy evidence rather than an end-user-supported configuration."
    foreach ($tool in @("Continue", "Aider", "OpenCode")) {
        Assert-True -Condition ($idePackageReadme -match [regex]::Escape($tool)) -Message "The separate coding-tools package should document $tool."
    }
    foreach ($milestone in @(22, 23, 24, 25)) {
        Assert-True -Condition ($roadmap -match "## Milestone $milestone") -Message "The engineering roadmap should retain Milestone $milestone details."
    }
    Assert-True -Condition ($readme -match "One Linux ComfyUI/SDXL image path has passed testing") -Message "README should state the bounded image baseline plainly."
    Assert-True -Condition ($readme -match "other media paths remain gated") -Message "README should clearly say unshipped media paths remain gated."
    Assert-True -Condition ($readme -notmatch "\b(10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3})\b") -Message "README should not contain a private address."
    Assert-True -Condition ($todo -match "Solution Architecture Review Backlog") -Message "TODO should include solution architecture backlog."
    Assert-True -Condition ($todo -match "\[x\] Add a milestone solution completeness audit") -Message "TODO should mark solution audit doc complete."
    Assert-True -Condition ($todo -match "\[ \] Provide or approve suitable non-generated repositories") -Message "TODO should track input-needed real repository targets."
    Assert-True -Condition ($todo -match "\[x\] Design a unified web UI") -Message "TODO should mark unified UI design complete."
    Assert-True -Condition ($todo -match "\[x\] Keep the UI evidence-first") -Message "TODO should mark evidence-first UI design complete."
    Assert-True -Condition ($todo -match "\[x\] Hand unified UI implementation to Milestone 22") -Message "TODO should close the Milestone 20 UI handoff."
    Assert-True -Condition ($todo -match "## Milestone 22: Unified Product UI And Task Composition") -Message "TODO should track UI implementation under Milestone 22."
    $roadmap = Get-Content -LiteralPath (Join-Path $repoRoot "ROADMAP.md") -Raw
    Assert-True -Condition ($roadmap -match "Windows Intel GPU/XPU") -Message "Roadmap should include Intel GPUs as a native image-provider candidate."
    Assert-True -Condition ($roadmap -match "Intel GPU support must pass installation, XPU acceleration, generation, metadata, recovery, cleanup, and typed-adapter gates") -Message "Intel GPU candidate should retain independent pass-before-ship gates."
    Assert-True -Condition ($roadmap -match "shared Linux provider as an optional advanced deployment") -Message "Roadmap should not require an external server for consumer image generation."
    Assert-True -Condition ($todo -match "\[ \] Validate a pinned Windows Intel GPU/XPU image-provider profile") -Message "TODO should track live Intel GPU provider validation."
    Assert-True -Condition ($roadmap -match "## Milestone 23: Native Local Image Generation") -Message "Roadmap should expose native local image generation as its own milestone."
    Assert-True -Condition ($roadmap -match "Linux ComfyUI/SDXL profile is live-validated") -Message "Image milestone should retain the validated Linux baseline."
    Assert-True -Condition ($roadmap -match "Cross-platform fixture contracts do not promote native Windows or macOS execution") -Message "Image milestone should not broaden Linux evidence."
    Assert-True -Condition ($todo -match "## Milestone 23: Native Local Image Generation") -Message "TODO should track native image-provider profiles separately."
    Assert-True -Condition ($roadmap -match "## Milestone 24: Local Music And Audio Generation") -Message "Roadmap should include local music and audio generation."
    foreach ($candidate in @("ACE-Step 1.5", "Stable Audio 3.0", "YuE", "MusicGen")) {
        Assert-True -Condition ($roadmap -match [regex]::Escape($candidate)) -Message "Music roadmap should retain candidate: $candidate"
    }
    foreach ($profile in @("Windows NVIDIA CUDA", "Windows Intel XPU", "Windows AMD ROCm", "Apple Silicon MLX", "Linux CUDA")) {
        Assert-True -Condition ($roadmap -match [regex]::Escape($profile)) -Message "Music roadmap should retain independent profile: $profile"
    }
    Assert-True -Condition ($roadmap -match "Candidate status alone must not add registry entries, scripts, adapters, templates, workflows, installer files, or model configuration") -Message "Music candidates should remain documentation-only until promotion."
    Assert-True -Condition ($roadmap -match "voice cloning" -and $roadmap -match "silent CPU fallback") -Message "Music roadmap should retain consent and accelerator-verification gates."
    Assert-True -Condition ($todo -match "## Milestone 24: Local Music And Audio Generation") -Message "TODO should track music provider evaluation."
    Assert-True -Condition ($todo -match "\[x\] Ship no music scripts, adapters, harnesses, templates, workflows, configuration, or registry entries") -Message "TODO should enforce the failed-candidate exclusion rule."
    Assert-True -Condition ($roadmap -match "## Milestone 25: Local Video Generation") -Message "Roadmap should include local video generation."
    foreach ($candidate in @("HunyuanVideo 1.5", "Wan2.2 TI2V-5B", "LTX-2.3")) {
        Assert-True -Condition ($roadmap -match [regex]::Escape($candidate)) -Message "Video roadmap should retain candidate: $candidate"
    }
    Assert-True -Condition ($roadmap -match "Windows Intel, Windows AMD, and Apple Silicon local video generation unavailable") -Message "Video roadmap should not overstate non-NVIDIA support."
    Assert-True -Condition ($roadmap -match "Candidate status must not add registry entries, scripts, adapters, harnesses, templates, workflows, configuration, runtime files, or installer automation") -Message "Video candidates should remain documentation-only until promotion."
    Assert-True -Condition ($roadmap -match "deepfake risk" -and $roadmap -match "generated-content disclosure") -Message "Video roadmap should retain identity and disclosure gates."
    Assert-True -Condition ($todo -match "## Milestone 25: Local Video Generation") -Message "TODO should track video provider evaluation."
    Assert-True -Condition ($todo -match "\[x\] Ship no video scripts, adapters, harnesses, templates, workflows, configuration, registry entries, runtime files, or installer automation") -Message "TODO should enforce the failed video-candidate exclusion rule."
    Assert-True -Condition ($roadmap -match "cross-platform core-engine updater") -Message "Roadmap should include automatic core-engine updates."
    Assert-True -Condition ($roadmap -match "stable releases published by the official GitHub repository") -Message "Core updates should use official GitHub releases."
    Assert-True -Condition ($roadmap.Contains('Never update a production installation with an unattended `git pull` or from a moving branch')) -Message "Core updater should reject moving source branches."
    foreach ($marker in @("checksum", "signature or attestation", "compatibility", "atomically", "previous known-good engine", "explicit user choice")) {
        Assert-True -Condition ($roadmap -match [regex]::Escape($marker)) -Message "Core update roadmap should retain safety marker: $marker"
    }
    Assert-True -Condition ($roadmap -match "local configuration, models, provider data, generated artifacts, and evidence") -Message "Core updates should preserve user-owned state."
    Assert-True -Condition ($todo -match "\[ \] Add opt-in automatic stable-release checks, downloads, and installation") -Message "TODO should track opt-in automatic engine updates."
    Assert-True -Condition ($todo -match "\[ \] Add compatibility preflight, atomic activation, post-update health checks, automatic rollback") -Message "TODO should track safe update activation and recovery."
}
Invoke-PackTest "sample scenario packs reference existing assets" {
    $scenarioPath = Join-Path $repoRoot "config/sample-scenario-packs.json"
    $registryPath = Join-Path $repoRoot "config/workflows.json"
    $docPath = Join-Path $repoRoot "docs/sample-scenario-packs.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $todoPath = Join-Path $repoRoot "TODO.md"

    Assert-True -Condition (Test-Path -LiteralPath $scenarioPath) -Message "Sample scenario pack catalog should exist."
    Assert-True -Condition (Test-Path -LiteralPath $docPath) -Message "Sample scenario pack docs should exist."

    $catalog = Get-Content -LiteralPath $scenarioPath -Raw | ConvertFrom-Json
    $registry = Get-Content -LiteralPath $registryPath -Raw | ConvertFrom-Json
    $doc = Get-Content -LiteralPath $docPath -Raw
    $readme = Get-Content -LiteralPath $readmePath -Raw
    $todo = Get-Content -LiteralPath $todoPath -Raw

    $workflowIds = @{}
    foreach ($workflow in $registry.workflows) {
        $workflowIds[$workflow.id] = $true
    }

    Assert-Equal -Actual $catalog.schemaVersion -Expected 1 -Message "Sample scenario pack schema version should be stable."
    foreach ($requiredScenario in @("legacy-migration", "config-refactoring", "bug-fixing", "security-review", "test-generation", "documentation-cleanup")) {
        Assert-True -Condition (@($catalog.scenarios | Where-Object { $_.id -eq $requiredScenario }).Count -eq 1) -Message "Scenario catalog should include $requiredScenario."
    }

    foreach ($scenario in @($catalog.scenarios)) {
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($scenario.title)) -Message "Scenario should include title: $($scenario.id)"
        Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($scenario.goal)) -Message "Scenario should include goal: $($scenario.id)"
        Assert-True -Condition ($scenario.recommendedPrompts.Count -gt 0) -Message "Scenario should list prompts: $($scenario.id)"
        Assert-True -Condition ($scenario.workflowIds.Count -gt 0) -Message "Scenario should list workflows: $($scenario.id)"
        Assert-True -Condition ($scenario.evidence.Count -gt 0) -Message "Scenario should list evidence: $($scenario.id)"

        foreach ($prompt in @($scenario.recommendedPrompts)) {
            Assert-True -Condition ($prompt -notmatch "^[A-Za-z]:|^/|\\|\.\.|192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|Users|OneDrive|itama|token|secret") -Message "Scenario prompt reference should stay sanitized: $prompt"
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot ".continue/prompts/$prompt.md")) -Message "Scenario prompt should exist: $prompt"
        }

        foreach ($agent in @($scenario.recommendedAgents)) {
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot ".continue/agents/$agent.md")) -Message "Scenario agent should exist: $agent"
        }

        foreach ($workflowId in @($scenario.workflowIds)) {
            Assert-True -Condition $workflowIds.ContainsKey($workflowId) -Message "Scenario workflow should exist: $workflowId"
        }

        foreach ($evidence in @($scenario.evidence)) {
            Assert-True -Condition ($evidence -notmatch "^[A-Za-z]:|^/|\\|\.\.|192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.|Users|OneDrive|itama|token|secret") -Message "Scenario evidence should stay sanitized: $evidence"
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $evidence)) -Message "Scenario evidence should exist: $evidence"
        }
    }

    Assert-True -Condition ($doc -match "Legacy migration") -Message "Scenario docs should list legacy migration."
    Assert-True -Condition ($doc -match "approved-write status") -Message "Scenario docs should avoid promoting write readiness."
    Assert-True -Condition ($engineeringIndex -match "docs/sample-scenario-packs.md") -Message "Engineering index should link scenario pack docs."
    Assert-True -Condition ($todo -match "sample scenario packs") -Message "TODO should track sample scenario packs."
}
Invoke-PackTest "release readiness gate checks core release invariants" {
    $scriptPath = Join-Path $repoRoot "scripts/test-release-readiness.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "release-readiness-test-$([guid]::NewGuid())"
    $outputPath = Join-Path $tempRoot "release-readiness.json"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-AllowDirty", "-SkipValidation", "-SkipTests", "-SkipPackageDryRun", "-AsJson", "-OutputPath", $outputPath)
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Release readiness gate should support non-recursive test mode."
        Assert-True -Condition (Test-Path -LiteralPath $outputPath) -Message "Release readiness gate should write JSON report."

        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        Assert-Equal -Actual $report.SchemaVersion -Expected 1 -Message "Release readiness report schema version should be stable."
        Assert-True -Condition ($report.OverallStatus -in @("pass", "warn", "skip")) -Message "Release readiness gate should not fail in skipped-command test mode."
        Assert-True -Condition (@($report.Checks | Where-Object { $_.Id -eq "workflow.registry" -and $_.Status -eq "pass" }).Count -eq 1) -Message "Release readiness gate should check workflow registry."
        Assert-True -Condition (@($report.Checks | Where-Object { $_.Id -eq "surface.parity" -and $_.Status -eq "pass" }).Count -eq 1) -Message "Release readiness gate should check surface parity."
        Assert-True -Condition (@($report.Checks | Where-Object { $_.Id -eq "validate-pack" -and $_.Status -eq "skip" }).Count -eq 1) -Message "Release readiness gate should record skipped validation."
        Assert-True -Condition ($result.Output -notmatch "192\.168\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[0-1])\.[0-9]{1,3}\.[0-9]{1,3}|token|secret") -Message "Release readiness output should stay sanitized."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "test-release-readiness", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-AllowDirty","-SkipTests"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve release readiness gate."
        Assert-True -Condition ($dispatch.Output -match "scripts/test-release-readiness\.ps1") -Message "Dispatcher should point at the release readiness script."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "model scorecard summarizes capability evidence without cross-surface inheritance" {
    $scriptPath = Join-Path $repoRoot "scripts/generate-model-scorecard.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $docPath = Join-Path $repoRoot "docs/model-scorecard.md"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "model-scorecard-test-$([guid]::NewGuid())"
    $jsonPath = Join-Path $tempRoot "scorecard.json"
    $markdownPath = Join-Path $tempRoot "scorecard.md"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-OutputPath", $jsonPath, "-MarkdownOutputPath", $markdownPath, "-AsJson")
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Model scorecard generation should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $jsonPath) -Message "Model scorecard should write JSON output."
        Assert-True -Condition (Test-Path -LiteralPath $markdownPath) -Message "Model scorecard should write Markdown output."

        $report = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
        $markdown = Get-Content -LiteralPath $markdownPath -Raw
        $doc = Get-Content -LiteralPath $docPath -Raw

        Assert-Equal -Actual $report.SchemaVersion -Expected 2 -Message "Model scorecard should emit capability contract v2."
        Assert-True -Condition ($report.ModelCount -ge 3) -Message "Model scorecard should include validated models."
        Assert-True -Condition ($report.CapabilityCount -gt $report.ModelCount) -Message "Scorecard should retain distinct surface and operation capabilities."
        Assert-True -Condition (@($report.Capabilities | Where-Object { $_.Model -eq "qwen3.5:9b" -and $_.Surface -eq "Continue Agent" -and $_.Operation -eq "scoped-write" -and $_.Status -eq "approved-write-ready" }).Count -eq 1) -Message "Scorecard should preserve exact qwen3.5 Continue Agent write evidence."
        Assert-True -Condition (@($report.Capabilities | Where-Object { $_.Model -eq "qwen3-coder:30b" }).Count -gt 1) -Message "Scorecard should retain qwen3-coder evidence per capability key."
        Assert-True -Condition (@($report.Capabilities | Where-Object { $_.Model -eq "N/A" -or $_.Model -eq "local-config" }).Count -eq 0) -Message "Scorecard should exclude non-model placeholders."
        Assert-True -Condition ($markdown -match "Model Scorecard") -Message "Markdown scorecard should include title."
        Assert-True -Condition ($doc -match "evidence-catalog\.tsv") -Message "Model scorecard doc should reference evidence catalog."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "generate-model-scorecard", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-AsJson"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve model scorecard."
        Assert-True -Condition ($dispatch.Output -match "scripts/generate-model-scorecard\.ps1") -Message "Dispatcher should point at the scorecard script."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "evidence dashboard summarizes catalog and surface status" {
    $scriptPath = Join-Path $repoRoot "scripts/generate-evidence-dashboard.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $docPath = Join-Path $repoRoot "docs/evidence-dashboard.md"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "evidence-dashboard-test-$([guid]::NewGuid())"
    $jsonPath = Join-Path $tempRoot "dashboard.json"
    $markdownPath = Join-Path $tempRoot "dashboard.md"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-OutputPath", $jsonPath, "-MarkdownOutputPath", $markdownPath, "-AsJson")
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Evidence dashboard generation should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $jsonPath) -Message "Evidence dashboard should write JSON output."
        Assert-True -Condition (Test-Path -LiteralPath $markdownPath) -Message "Evidence dashboard should write Markdown output."

        $report = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
        $markdown = Get-Content -LiteralPath $markdownPath -Raw
        $doc = Get-Content -LiteralPath $docPath -Raw

        Assert-Equal -Actual $report.SchemaVersion -Expected 2 -Message "Evidence dashboard should emit capability contract v2."
        Assert-True -Condition ($report.EvidenceCount -ge 20) -Message "Evidence dashboard should include catalog rows."
        Assert-True -Condition ($report.SurfaceCount -ge 4) -Message "Evidence dashboard should include maintained and documentation-only candidate surfaces."
        Assert-True -Condition ($report.ModelCount -ge 3) -Message "Evidence dashboard should include validated models."
        Assert-True -Condition (@($report.StatusCounts | Where-Object { $_.Status -eq "approved-write-ready" }).Count -eq 1) -Message "Evidence dashboard should include approved-write-ready counts."
        Assert-True -Condition (@($report.StatusCounts | Where-Object { $_.Status -eq "validated-by-tests" }).Count -eq 1) -Message "Evidence dashboard should include validated-by-tests counts."
        Assert-True -Condition (@($report.OperationCounts | Where-Object { $_.Operation -eq "scoped-write" }).Count -eq 1) -Message "Evidence dashboard should summarize operation-specific evidence."
        Assert-True -Condition (@($report.ValidationModeCounts | Where-Object { $_.ValidationMode -eq "editor-agent" }).Count -eq 1) -Message "Evidence dashboard should summarize validation modes."
        Assert-True -Condition (@($report.SurfaceReadiness | Where-Object { $_.Id -eq "continue" -and $_.SupportTier -eq "candidate" -and $_.ValidationLevel -eq "legacy-evidence-only" -and $_.SupportedActivities -eq 0 -and $_.ValidatedActivities -eq 1 }).Count -eq 1) -Message "Evidence dashboard should preserve Continue as legacy evidence only."
        Assert-Equal -Actual $report.SourceSurfaceSolutions -Expected "config/agent-surface-solutions.json" -Message "Evidence dashboard should identify the surface solution catalog."
        Assert-True -Condition ($report.SurfaceSolutionCount -ge 4) -Message "Evidence dashboard should include active surface solution statuses."
        Assert-True -Condition (@($report.SurfaceSolutionReadiness | Where-Object { $_.Id -eq "continue" -and $_.InstallStatus -eq "retired" -and $_.ConfigureStatus -eq "retired" -and $_.TestStatus -eq "retired" }).Count -eq 1) -Message "Evidence dashboard should preserve the legacy Continue boundary."
        Assert-True -Condition (@($report.SurfaceSolutionReadiness | Where-Object { $_.Id -eq "openhands" -and $_.InstallStatus -eq "blocked" -and $_.ConfigureStatus -eq "blocked" }).Count -eq 1) -Message "Evidence dashboard should preserve blocked surface status."
        Assert-True -Condition ($markdown -match "Evidence Dashboard") -Message "Markdown dashboard should include title."
        Assert-True -Condition ($markdown -match "Install Configure Test") -Message "Markdown dashboard should include install/configure/test status."
        Assert-True -Condition ($doc -match "agent-surface-capabilities\.json") -Message "Evidence dashboard doc should reference surface matrix."
        Assert-True -Condition ($doc -match "agent-surface-solutions\.json") -Message "Evidence dashboard doc should reference surface solution catalog."
        Assert-True -Condition ($doc -match "\| Evidence records \| $($report.EvidenceCount) \|" -and $doc -match "\| Distinct model-field values \| $($report.ModelCount) \|") -Message "Evidence wiki snapshot totals should match the generated dashboard."
        foreach ($status in $report.StatusCounts) {
            Assert-True -Condition ($doc -match "\| ``$([regex]::Escape($status.Status))`` \| $($status.Count) \|") -Message "Evidence wiki should include the current $($status.Status) count."
        }
        foreach ($surface in $report.SurfaceSolutionReadiness) {
            Assert-True -Condition ($doc -match [regex]::Escape("| $($surface.Name) |")) -Message "Evidence wiki should describe the tracked $($surface.Name) surface."
        }
        Assert-True -Condition ($doc -match "Generated sample \| $(@($report.ValidationModeCounts | Where-Object ValidationMode -eq 'generated-sample')[0].Count) \|" -and $doc -match "Local endpoint \| $(@($report.ValidationModeCounts | Where-Object ValidationMode -eq 'local-endpoint')[0].Count) \|") -Message "Evidence wiki validation-mode counts should match the generated dashboard."
        Assert-True -Condition ($doc -match "Evidence-Catalog" -and $doc -match "Capability-Evidence-Contract") -Message "Evidence wiki should link to its exact contract and catalog pages."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "generate-evidence-dashboard", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-AsJson"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve evidence dashboard."
        Assert-True -Condition ($dispatch.Output -match "scripts/generate-evidence-dashboard\.ps1") -Message "Dispatcher should point at the evidence dashboard script."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "beginner setup plan maps first-run commands to workflows" {
    $scriptPath = Join-Path $repoRoot "scripts/get-beginner-setup-plan.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $docPath = Join-Path $repoRoot "docs/beginner-setup-mode.md"
    $setupPathsPath = Join-Path $repoRoot "docs/setup-paths.md"
    $readmePath = Join-Path $repoRoot "README.md"
    $todoPath = Join-Path $repoRoot "TODO.md"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "beginner-setup-test-$([guid]::NewGuid())"
    $jsonPath = Join-Path $tempRoot "beginner-plan.json"
    $markdownPath = Join-Path $tempRoot "beginner-plan.md"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Platform", "windows", "-OutputPath", $jsonPath, "-MarkdownOutputPath", $markdownPath, "-AsJson")
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Beginner setup plan generation should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $jsonPath) -Message "Beginner setup plan should write JSON output."
        Assert-True -Condition (Test-Path -LiteralPath $markdownPath) -Message "Beginner setup plan should write Markdown output."

        $report = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
        $markdown = Get-Content -LiteralPath $markdownPath -Raw
        $doc = Get-Content -LiteralPath $docPath -Raw
        $setupPaths = Get-Content -LiteralPath $setupPathsPath -Raw
        $readme = Get-Content -LiteralPath $readmePath -Raw
        $todo = Get-Content -LiteralPath $todoPath -Raw

        Assert-Equal -Actual $report.SchemaVersion -Expected 1 -Message "Beginner setup plan schema version should be stable."
        Assert-Equal -Actual $report.Platform -Expected "windows" -Message "Beginner setup plan should preserve selected platform."
        Assert-True -Condition ($report.StepCount -ge 8) -Message "Beginner setup plan should include the first-run path."
        Assert-True -Condition (@($report.Steps | Where-Object { $_.WorkflowId -eq "test-local-agent-health" }).Count -eq 1) -Message "Beginner setup plan should include health check."
        Assert-True -Condition (@($report.Steps | Where-Object { $_.WorkflowId -eq "generate-evidence-dashboard" }).Count -eq 1) -Message "Beginner setup plan should include evidence dashboard."
        Assert-True -Condition (@($report.Steps | Where-Object { $_.WorkflowId -eq "apply-agent-config" -and $_.RequiresReviewBeforeApply -eq $true }).Count -eq 1) -Message "Beginner setup plan should require review before config apply."
        Assert-True -Condition ($markdown -match "Beginner Setup Plan") -Message "Beginner setup markdown should include title."
        Assert-True -Condition ($markdown -match "<your-project-path>") -Message "Beginner setup markdown should preserve target placeholder."
        Assert-True -Condition ($doc -match "RequiresReviewBeforeApply") -Message "Beginner setup docs should explain review boundary."
        Assert-True -Condition ($doc -match "docs/setup-paths.md") -Message "Beginner setup docs should link setup paths."
        Assert-True -Condition ($setupPaths -match "Beginner Path") -Message "Setup paths doc should define beginner path."
        Assert-True -Condition ($setupPaths -match "Team Or Enterprise Path") -Message "Setup paths doc should define team or enterprise path."
        Assert-True -Condition ($setupPaths -match "audit evidence") -Message "Setup paths doc should cover audit evidence."
        Assert-True -Condition ($setupPaths -match "Beginner-friendly does not mean weaker safety") -Message "Setup paths doc should preserve shared safety boundary."
        Assert-True -Condition ($engineeringIndex -match "docs/setup-paths.md") -Message "Engineering index should link setup paths doc."
        Assert-True -Condition ($todo -match "\[x\] Keep beginner-friendly local setup guidance aligned with enterprise-safe review and audit guidance") -Message "TODO should mark setup path alignment complete."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "get-beginner-setup-plan", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-AsJson"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve beginner setup plan."
        Assert-True -Condition ($dispatch.Output -match "scripts/get-beginner-setup-plan\.ps1") -Message "Dispatcher should point at the beginner setup script."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "Haven 42 menu groups workflows by user intent" {
    $scriptPath = Join-Path $repoRoot "scripts/show-haven-42-menu.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $docPath = Join-Path $repoRoot "docs/haven-42-menu.md"
    $appendixPath = Join-Path $repoRoot "docs/script-reference-appendix.md"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "agent-menu-test-$([guid]::NewGuid())"
    $jsonPath = Join-Path $tempRoot "agent-menu.json"
    $markdownPath = Join-Path $tempRoot "agent-menu.md"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-Platform", "windows", "-OutputPath", $jsonPath, "-MarkdownOutputPath", $markdownPath, "-AsJson")
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Haven 42 menu generation should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $jsonPath) -Message "Haven 42 menu should write JSON output."
        Assert-True -Condition (Test-Path -LiteralPath $markdownPath) -Message "Haven 42 menu should write Markdown output."

        $report = Get-Content -LiteralPath $jsonPath -Raw | ConvertFrom-Json
        $markdown = Get-Content -LiteralPath $markdownPath -Raw
        $doc = Get-Content -LiteralPath $docPath -Raw
        $appendix = Get-Content -LiteralPath $appendixPath -Raw

        Assert-Equal -Actual $report.SchemaVersion -Expected 1 -Message "Haven 42 menu schema version should be stable."
        Assert-Equal -Actual $report.Platform -Expected "windows" -Message "Haven 42 menu should preserve selected platform."
        Assert-True -Condition ($report.MenuItemCount -ge 7) -Message "Haven 42 menu should include the core user intents."
        foreach ($requiredItem in @("first-time-setup", "health-check", "model-choice", "install-configure", "validate-model-agent", "review-evidence", "cleanup", "release-readiness")) {
            Assert-True -Condition (@($report.MenuItems | Where-Object { $_.Id -eq $requiredItem }).Count -eq 1) -Message "Haven 42 menu should include $requiredItem."
        }
        Assert-True -Condition (@($report.MenuItems | Where-Object { $_.PrimaryWorkflowId -eq "get-beginner-setup-plan" -and $_.BeginnerRecommended -eq $true }).Count -eq 1) -Message "Haven 42 menu should recommend the beginner setup plan."
        Assert-True -Condition (@($report.MenuItems | Where-Object { $_.PrimaryWorkflowId -eq "install-pack-assets" -and $_.Command -match "-DryRun" }).Count -eq 1) -Message "Haven 42 menu should keep install/configure dry-run first."
        Assert-Equal -Actual $report.SurfaceCount -Expected 2 -Message "Haven 42 menu should include only promoted supported surfaces."
        Assert-Equal -Actual $report.SourceSolutionCatalog -Expected "config/agent-surface-solutions.json" -Message "Haven 42 menu should identify the solution catalog."
        foreach ($hiddenSurface in @("continue", "openhands")) {
            Assert-Equal -Actual @($report.AgentSurfaces | Where-Object { $_.Id -eq $hiddenSurface }).Count -Expected 0 -Message "$hiddenSurface should be excluded from the default agent menu."
        }
        Assert-True -Condition (@($report.AgentSurfaces | Where-Object { $_.Id -eq "aider" -and $_.InstallStatus -eq "supported" -and $_.ConfigureStatus -eq "supported" -and $_.TestStatus -eq "validated" }).Count -eq 1) -Message "Haven 42 menu should include supported Aider status."
        Assert-True -Condition (@($report.AgentSurfaces | Where-Object { $_.Id -eq "opencode" -and $_.InstallStatus -eq "supported" -and $_.ConfigureStatus -eq "supported" -and $_.TestStatus -eq "validated" }).Count -eq 1) -Message "Haven 42 menu should include supported OpenCode status."
        Assert-Equal -Actual $report.Appendix -Expected "docs/script-reference-appendix.md" -Message "Haven 42 menu should point at the script appendix."
        Assert-True -Condition ($markdown -match "Haven 42 Menu") -Message "Haven 42 menu markdown should include title."
        Assert-True -Condition ($markdown -match "First-Time Setup") -Message "Haven 42 menu markdown should include first-time setup."
        Assert-True -Condition ($markdown -match "agent-surface-solutions\.json") -Message "Haven 42 menu markdown should reference the solution catalog."
        Assert-True -Condition ($doc -match "primary human-facing navigation") -Message "Haven 42 menu docs should explain the menu role."
        Assert-True -Condition ($doc -match "agent-surface-solutions\.json") -Message "Haven 42 menu docs should reference the solution catalog."
        Assert-True -Condition ($appendix -match "individual script documentation") -Message "Script appendix should preserve detailed script docs."
        Assert-True -Condition ($result.Output -notmatch "192\.168\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[0-1])\.[0-9]{1,3}\.[0-9]{1,3}|Users\\|OneDrive|itama|token|secret") -Message "Haven 42 menu output should stay sanitized."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "show-haven-42-menu", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-AsJson"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve the Haven 42 menu."
        Assert-True -Condition ($dispatch.Output -match "scripts/show-haven-42-menu\.ps1") -Message "Dispatcher should point at the Haven 42 menu script."
        Assert-True -Condition ($dispatch.Output -notmatch "192\.168\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[0-1])\.[0-9]{1,3}\.[0-9]{1,3}|Users\\|OneDrive|itama|token|secret") -Message "Haven 42 menu dispatcher output should stay sanitized."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "local agent health check reports setup status" {
    $scriptPath = Join-Path $repoRoot "scripts/test-local-agent-health.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "continue-health-test-$([guid]::NewGuid())"
    $outputPath = Join-Path $tempRoot "health.json"

    try {
        New-Item -ItemType Directory -Force -Path $tempRoot | Out-Null

        $result = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-TargetRepo", $repoRoot, "-SkipOllama", "-AsJson", "-OutputPath", $outputPath)
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Local agent health check should succeed for a fixture repo."
        Assert-True -Condition (Test-Path -LiteralPath $outputPath) -Message "Local agent health check should write JSON report."

        $report = Get-Content -LiteralPath $outputPath -Raw | ConvertFrom-Json
        Assert-Equal -Actual $report.SchemaVersion -Expected 1 -Message "Health report schema version should be stable."
        Assert-True -Condition ($report.OverallStatus -in @("pass", "warn", "skip")) -Message "Health report should not fail for the pack repository."
        Assert-True -Condition ($report.OllamaCheckSkipped -eq $true) -Message "Health report should record skipped Ollama check."
        Assert-True -Condition (@($report.Checks | Where-Object { $_.Id -eq "config.references" -and $_.Status -eq "pass" }).Count -eq 1) -Message "Health check should verify config references."
        Assert-True -Condition ($result.Output -notmatch "192\.168\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[0-1])\.[0-9]{1,3}\.[0-9]{1,3}|Users\\|OneDrive|itama|https?://[^\s/@]+:[^\s/@]+@|api[_-]?key|authorization|bearer\s+") -Message "Health check output should stay sanitized."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "test-local-agent-health", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-SkipOllama","-AsJson"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve health check."
        Assert-True -Condition ($dispatch.Output -match "scripts/test-local-agent-health\.ps1") -Message "Dispatcher should point at the health check script."
        Assert-True -Condition ($dispatch.Output -notmatch "192\.168\.[0-9]{1,3}\.[0-9]{1,3}|10\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}|172\.(1[6-9]|2[0-9]|3[0-1])\.[0-9]{1,3}\.[0-9]{1,3}|Users\\|OneDrive|itama|token|secret") -Message "Health check dispatcher output should stay sanitized."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "local agent cleanup workflow is dry-run first" {
    $scriptPath = Join-Path $repoRoot "scripts/cleanup-local-agent-artifacts.ps1"
    $dispatcherPath = Join-Path $repoRoot "scripts/invoke-workflow.ps1"
    $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "continue-cleanup-test-$([guid]::NewGuid())"
    $runtimeFile = Join-Path $tempRoot "runtime-validation-output/run/raw-output.md"
    $sampleFile = Join-Path $tempRoot "runtime-validation-output/sample-repositories/python-api/SAMPLE-METADATA.md"
    $backupFile = Join-Path $tempRoot ".continue.backup-20260713/config.yaml"
    $dryRunPath = Join-Path $tempRoot "cleanup-dry-run.json"
    $applyPath = Join-Path $tempRoot "cleanup-apply.json"

    try {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $runtimeFile) | Out-Null
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $sampleFile) | Out-Null
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $backupFile) | Out-Null
        Set-Content -LiteralPath $runtimeFile -Value "raw local output"
        Set-Content -LiteralPath $sampleFile -Value "generated sample"
        Set-Content -LiteralPath $backupFile -Value "backup"

        $dryRun = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-TargetRepo", $tempRoot, "-AsJson", "-OutputPath", $dryRunPath)
        Assert-Equal -Actual $dryRun.ExitCode -Expected 0 -Message "Cleanup dry run should succeed."
        Assert-True -Condition (Test-Path -LiteralPath $runtimeFile) -Message "Cleanup dry run should not remove runtime output."
        Assert-True -Condition (Test-Path -LiteralPath $backupFile) -Message "Cleanup dry run should not remove backups."

        $dryRunReport = Get-Content -LiteralPath $dryRunPath -Raw | ConvertFrom-Json
        Assert-Equal -Actual $dryRunReport.SchemaVersion -Expected 1 -Message "Cleanup report schema version should be stable."
        Assert-True -Condition ($dryRunReport.Applied -eq $false) -Message "Cleanup dry-run report should state it was not applied."
        Assert-True -Condition ($dryRunReport.ItemCount -ge 2) -Message "Cleanup dry run should find runtime output and backup artifacts."
        Assert-True -Condition (@($dryRunReport.Items | Where-Object { $_.Category -eq "runtime-output" }).Count -eq 1) -Message "Cleanup dry run should include runtime output."
        Assert-True -Condition (@($dryRunReport.Items | Where-Object { $_.Category -eq "backup" }).Count -eq 1) -Message "Cleanup dry run should include backup folders."

        $dispatch = Invoke-CommandCapture -FilePath $dispatcherPath -Arguments @("-WorkflowId", "cleanup-local-agent-artifacts", "-DryRun", "-Json", "-WorkflowArgumentsJson", '["-AsJson"]')
        Assert-Equal -Actual $dispatch.ExitCode -Expected 0 -Message "Workflow dispatcher should resolve cleanup workflow."
        Assert-True -Condition ($dispatch.Output -match "scripts/cleanup-local-agent-artifacts\.ps1") -Message "Dispatcher should point at the cleanup script."

        $apply = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-TargetRepo", $tempRoot, "-Apply", "-AsJson", "-OutputPath", $applyPath)
        Assert-Equal -Actual $apply.ExitCode -Expected 0 -Message "Cleanup apply should succeed for disposable temp artifacts."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $tempRoot "runtime-validation-output"))) -Message "Cleanup apply should remove runtime output."
        Assert-True -Condition (-not (Test-Path -LiteralPath (Split-Path -Parent $backupFile))) -Message "Cleanup apply should remove backup folders."

        $applyReport = Get-Content -LiteralPath $applyPath -Raw | ConvertFrom-Json
        Assert-True -Condition ($applyReport.Applied -eq $true) -Message "Cleanup apply report should state it was applied."
        Assert-True -Condition (@($applyReport.Items | Where-Object { $_.Removed -eq $true }).Count -ge 2) -Message "Cleanup apply report should mark removed items."
    }
    finally {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
Invoke-PackTest "wiki synchronization is deterministic and hosted" {
    $syncPath = Join-Path $repoRoot "scripts/sync-wiki.ps1"
    $mapPath = Join-Path $repoRoot "config/wiki-sync.tsv"
    $navigationPath = Join-Path $repoRoot "config/wiki-navigation.tsv"
    $retiredPath = Join-Path $repoRoot "config/wiki-retired-pages.txt"
    $workflowPath = Join-Path $repoRoot ".github/workflows/validate-pack.yml"
    $maintenancePath = Join-Path $repoRoot "docs/wiki-maintenance.md"
    $tempWiki = Join-Path ([System.IO.Path]::GetTempPath()) "wiki-sync-test-$([guid]::NewGuid())"
    try {
        New-Item -ItemType Directory -Path $tempWiki | Out-Null
        $entries = @(Import-Csv -LiteralPath $mapPath -Delimiter "`t")
        $navigationEntries = @(Import-Csv -LiteralPath $navigationPath -Delimiter "`t")
        Assert-True -Condition ($entries.Count -ge 40) -Message "Wiki map should cover the maintained documentation set."
        Assert-Equal -Actual @($entries.page | Sort-Object -Unique).Count -Expected $entries.Count -Message "Wiki destination pages should be unique."
        Assert-True -Condition ($navigationEntries.Count -ge 10 -and $navigationEntries.Count -le 25) -Message "Primary wiki navigation should remain a compact 10-to-25-link allowlist."
        Assert-Equal -Actual @($navigationEntries.page | Sort-Object -Unique).Count -Expected $navigationEntries.Count -Message "Wiki navigation destinations should be unique."
        foreach ($navigationEntry in $navigationEntries) {
            Assert-True -Condition ($entries.page -ccontains $navigationEntry.page) -Message "Wiki navigation should reference a mapped page: $($navigationEntry.page)"
        }
        foreach ($entry in $entries) {
            Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $entry.source) -PathType Leaf) -Message "Mapped wiki source should exist: $($entry.source)"
        }
        Assert-True -Condition ((Get-Content -LiteralPath $retiredPath -Raw) -match "Cline-CLI-Model-Testing\.md") -Message "Retired Cline wiki automation should stay removed."

        $syncResult = Invoke-CommandCapture -FilePath $syncPath -Arguments @("-WikiPath", $tempWiki)
        Assert-Equal -Actual $syncResult.ExitCode -Expected 0 -Message "Wiki synchronization should populate an empty wiki directory."
        $sidebar = Get-Content -LiteralPath (Join-Path $tempWiki "_Sidebar.md") -Raw
        Assert-True -Condition ($sidebar -match "\*\*Get started\*\*" -and $sidebar -match "\*\*Engineering\*\*") -Message "Wiki sidebar should preserve compact grouped end-user-first navigation."
        $engineeringPage = Get-Content -LiteralPath (Join-Path $tempWiki "Eng-Evidence-Catalog.md") -Raw
        Assert-True -Condition ($engineeringPage -match "Internal engineering page" -and $engineeringPage -match "blob/main/docs/evidence-catalog\.md") -Message "Engineering wiki pages should identify and link their canonical repository document."
        $syncSource = Get-Content -LiteralPath $syncPath -Raw
        Assert-True -Condition ($syncSource -match "exactly one newline" -and $syncSource -match "exactly one level-one heading" -and $syncSource -match "Broken wiki link" -and $syncSource -match "Wiki-style link inside a Markdown table") -Message "Wiki synchronization should validate final newlines, page structure, table-compatible link syntax, and internal links."
        Assert-True -Condition ($syncSource.IndexOf("Mapped wiki source must contain exactly one level-one heading", [System.StringComparison]::Ordinal) -lt $syncSource.IndexOf("WriteAllBytes", [System.StringComparison]::Ordinal)) -Message "Wiki synchronization should validate every mapped source before writing a page."
        Assert-Equal -Actual ([regex]::Matches($sidebar, '(?m)^- \[').Count) -Expected ($navigationEntries.Count + 1) -Message "Wiki sidebar should expose only Home plus the navigation allowlist."
        $checkResult = Invoke-CommandCapture -FilePath $syncPath -Arguments @("-WikiPath", $tempWiki, "-Check")
        Assert-Equal -Actual $checkResult.ExitCode -Expected 0 -Message "Wiki check should pass immediately after synchronization."
        Set-Content -LiteralPath (Join-Path $tempWiki "Home.md") -Value "stale" -NoNewline
        $staleResult = Invoke-CommandCapture -FilePath $syncPath -Arguments @("-WikiPath", $tempWiki, "-Check")
        Assert-True -Condition ($staleResult.ExitCode -ne 0) -Message "Wiki check should reject stale mapped content."

        $workflow = Get-Content -LiteralPath $workflowPath -Raw
        $maintenance = Get-Content -LiteralPath $maintenancePath -Raw
        Assert-True -Condition ($workflow -match "name: Wiki synchronization" -and $workflow -match "sync-wiki\.linux\.sh.+--check") -Message "Hosted CI should compare the live wiki to mapped sources."
        Assert-True -Condition ($maintenance -match "commit the wiki before pushing the main repository") -Message "Wiki docs should define two-repository change order."
    }
    finally {
        Remove-Item -LiteralPath $tempWiki -Recurse -Force -ErrorAction SilentlyContinue
    }
}

Invoke-PackTest "hosted CI verifier enforces exact-SHA cross-platform completion" {
    $windowsPath = Join-Path $repoRoot "scripts/verify-hosted-ci.ps1"
    $sharedPath = Join-Path $repoRoot "scripts/verify-hosted-ci.shared.sh"
    $linuxPath = Join-Path $repoRoot "scripts/verify-hosted-ci.linux.sh"
    $macosPath = Join-Path $repoRoot "scripts/verify-hosted-ci.macos.sh"
    $docPath = Join-Path $repoRoot "docs/hosted-ci-verification.md"
    $queuePath = Join-Path $repoRoot "docs/autonomous-maintainer-queue.md"

    foreach ($path in @($windowsPath, $sharedPath, $linuxPath, $macosPath, $docPath, $queuePath)) {
        Assert-True -Condition (Test-Path -LiteralPath $path) -Message "Hosted CI verifier asset should exist: $path"
    }

    $windows = Get-Content -LiteralPath $windowsPath -Raw
    $shared = Get-Content -LiteralPath $sharedPath -Raw
    $doc = Get-Content -LiteralPath $docPath -Raw
    $queue = Get-Content -LiteralPath $queuePath -Raw

    foreach ($content in @($windows, $shared)) {
        Assert-True -Condition ($content -match "40") -Message "Verifier should require a full commit SHA."
        Assert-True -Condition ($content -match "--commit") -Message "Verifier should discover runs by commit."
        Assert-True -Condition ($content -match "headSha") -Message "Verifier should compare the hosted run SHA."
        Assert-True -Condition ($content -match "run.+watch") -Message "Verifier should wait for the hosted run."
        Assert-True -Condition ($content -match "--exit-status") -Message "Verifier should propagate hosted run failure."
        Assert-True -Condition ($content -match "--log-failed") -Message "Verifier should retrieve failed logs."
        foreach ($job in @("Wiki synchronization", "Windows PowerShell validation", "Linux script smoke tests", "macOS script smoke tests")) {
            Assert-True -Condition ($content -match [regex]::Escape($job)) -Message "Verifier should require hosted job: $job"
        }
        foreach ($state in @("Pushed", "CI running", "CI passed", "CI failed")) {
            Assert-True -Condition ($content -match [regex]::Escape($state)) -Message "Verifier should report state: $state"
        }
        Assert-True -Condition ($content -match "exact run API request is authoritative") -Message "Verifier should treat auth-status preflight as advisory and actual run access as authoritative."
    }

    Assert-True -Condition ($doc -match "exact 40-character commit SHA") -Message "Hosted CI docs should require exact-SHA verification."
    Assert-True -Condition ($doc -match "Never reuse a successful run") -Message "Hosted CI docs should reject stale run evidence."
    Assert-True -Condition ($doc -match "failed .*gh auth status.* preflight as advisory") -Message "Hosted CI docs should explain advisory auth-status handling."
    Assert-True -Condition ($queue -match 'Never call a push successful before `CI passed`') -Message "Maintainer queue should forbid premature success claims."
}
Invoke-PackTest "model residency policy is applied across runtime and config paths" {
    $samplePolicy = Join-Path $repoRoot "config/model-runtime-policy.sample.json"
    $policyReader = Join-Path $repoRoot "scripts/get-model-runtime-policy.ps1"
    $shellPolicyReader = Join-Path $repoRoot "scripts/get-model-runtime-policy.shared.sh"
    $paths = @(
        "scripts/run-language-workflow-matrix.ps1",
        "scripts/run-language-workflow-matrix.shared.sh",
        "scripts/test-agent-cli-surface-models.ps1",
        "scripts/test-agent-cli-surface-models.shared.sh",
        "scripts/test-continue-cli-models.ps1",
        "scripts/test-continue-cli-models.shared.sh",
        "scripts/test-local-agent-models.ps1",
        "scripts/test-local-agent-models.shared.sh",
        "scripts/apply-recommended-agent-config.ps1",
        "scripts/apply-recommended-agent-config.shared.sh",
        "scripts/install-continue-pack.ps1",
        "scripts/install-continue-pack.shared.sh",
        "scripts/install-validated-model.ps1",
        "scripts/install-validated-model.shared.sh",
        "scripts/run-continue-with-runtime-policy.ps1",
        "scripts/run-continue-with-runtime-policy.shared.sh"
    ) | ForEach-Object { Join-Path $repoRoot $_ }
    $policy = Get-Content -LiteralPath $samplePolicy -Raw | ConvertFrom-Json
    Assert-Equal -Actual $policy.residencyMode -Expected "unload-after-run" -Message "Default policy should unload models."
    Assert-Equal -Actual $policy.maxResidentModels -Expected 1 -Message "Default policy should allow one resident model."
    foreach ($path in @($policyReader, $shellPolicyReader) + $paths) { Assert-True -Condition (Test-Path -LiteralPath $path) -Message "Residency policy asset should exist: $path" }
    foreach ($path in $paths) { Assert-True -Condition ((Get-Content -LiteralPath $path -Raw) -match "model-runtime-policy|runtimePolicy|RUNTIME_RESIDENCY_MODE") -Message "Runner should consume the residency policy: $path" }
    $continueLauncher = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/run-continue-with-runtime-policy.ps1") -Raw
    Assert-True -Condition ($continueLauncher -match "Invoke-OllamaUnload") -Message "Continue launcher should explicitly unload models."
    Assert-True -Condition ($continueLauncher -match "Resolve-ExternalCommand") -Message "Continue launcher should use shared OS-aware command resolution."
    $commandResolver = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/CommandResolution.psm1") -Raw
    Assert-True -Condition ($commandResolver -match "windows-cmd-shim" -and $commandResolver -match "ChangeExtension") -Message "Shared command resolution should support Windows npm cmd shims."
}

Invoke-PackTest "ComfyUI setup guide preserves the validated secure provider profile" {
    $path = Join-Path $repoRoot "docs/comfyui-image-provider-setup.md"
    Assert-True -Condition (Test-Path -LiteralPath $path -PathType Leaf) -Message "ComfyUI setup guide should exist."
    $content = Get-Content -LiteralPath $path -Raw

    foreach ($marker in @(
        "v0.28.2",
        "306af3a8771a8232d26bd20acbfc6b07f862ad2b",
        "2.11.0+cu126",
        "31e35c80fc4829d14f90153f4c74cd59c90b779f6afe05a74cd6120b893f7e5b",
        "127.0.0.1:8188",
        "--disable-metadata",
        "--disable-all-custom-nodes",
        "--disable-api-nodes",
        "NoNewPrivileges=true",
        "ProtectSystem=strict",
        "sha256sum --check",
        "SSH tunneling",
        "ProviderRetainedOutput",
        "moving branch",
        "scripts, templates, workflows, or configuration"
    )) {
        Assert-True -Condition ($content.Contains($marker)) -Message "ComfyUI setup guide should retain marker: $marker"
    }

    Assert-True -Condition ($content -match "(?i)dedicated Ed25519 key") -Message "Guide should require a dedicated SSH key."
    Assert-True -Condition ($content -match "(?i)Never copy or transmit the private key") -Message "Guide should protect the private key."
    Assert-True -Condition ($content -notmatch "\b(10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3})\b") -Message "Guide should not contain a private address."
    Assert-True -Condition ($content -notmatch "ssh-ed25519\s+AAAA[A-Za-z0-9+/]+") -Message "Guide should not contain an actual public key."
}

Invoke-PackTest "desktop runtime and IPC contracts are pinned and fail closed" {
    $dependencyPath = Join-Path $repoRoot "docs/desktop-runtime-dependency-evaluation.md"
    $resolutionPath = Join-Path $repoRoot "docs/desktop-dependency-resolution-evidence.md"
    $contractDocPath = Join-Path $repoRoot "docs/desktop-ipc-contract.md"
    $storageDocPath = Join-Path $repoRoot "docs/desktop-storage-and-updates.md"
    $ipcPath = Join-Path $repoRoot "config/desktop-ipc-contract.json"
    $policyPath = Join-Path $repoRoot "config/desktop-capability-policy.json"
    $storagePath = Join-Path $repoRoot "config/desktop-storage-contract.json"
    $updatePath = Join-Path $repoRoot "config/core-update-manifest-contract.json"
    foreach ($path in @($dependencyPath, $resolutionPath, $contractDocPath, $storageDocPath, $ipcPath, $policyPath, $storagePath, $updatePath)) {
        Assert-True -Condition (Test-Path -LiteralPath $path -PathType Leaf) -Message "Desktop contract asset should exist: $path"
    }

    $dependency = Get-Content -LiteralPath $dependencyPath -Raw
    $resolution = Get-Content -LiteralPath $resolutionPath -Raw
    $contractDoc = Get-Content -LiteralPath $contractDocPath -Raw
    $ipc = Get-Content -LiteralPath $ipcPath -Raw | ConvertFrom-Json
    $policy = Get-Content -LiteralPath $policyPath -Raw | ConvertFrom-Json
    $portablePolicy = Get-Content -LiteralPath (Join-Path $repoRoot "config/portable-development-package-contract.json") -Raw | ConvertFrom-Json
    $storage = Get-Content -LiteralPath $storagePath -Raw | ConvertFrom-Json
    $update = Get-Content -LiteralPath $updatePath -Raw | ConvertFrom-Json
    $wikiMap = Get-Content -LiteralPath (Join-Path $repoRoot "config/wiki-sync.tsv") -Raw

    foreach ($marker in @("architecture-approved but not admitted for shipment", "2.11.5", "19.2.8", "8.1.5", "7.0.2", "24.18.0", "1.97.1", "6.21.0", "not a cross-compiler")) {
        Assert-True -Condition ($dependency.Contains($marker)) -Message "Desktop dependency review should retain marker: $marker"
    }
    foreach ($excluded in @("Electron", "remote JavaScript", "generic filesystem plugin", "updater plugin")) {
        Assert-True -Condition ($dependency.Contains($excluded)) -Message "Desktop dependency review should retain excluded surface: $excluded"
    }
    foreach ($marker in @("blocked; do not admit desktop runtime manifests or scaffolding", "Node.js", "24.18.0", "npm", "11.16.0", "89", "443 third-party packages", "247", "RUSTSEC-2025-0081", "RUSTSEC-2024-0429", "PyInstaller", "6.21.0", "zero known vulnerabilities", "GitHub reported no build attestation")) {
        Assert-True -Condition ($resolution.Contains($marker)) -Message "Desktop dependency resolution should retain marker: $marker"
    }
    Assert-True -Condition ($resolution -notmatch "\b(10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3})\b") -Message "Desktop dependency evidence should not contain a private address."
    foreach ($unadmitted in @("package.json", "Cargo.toml", "Cargo.lock")) {
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $repoRoot $unadmitted))) -Message "Blocked desktop runtime asset should remain unadmitted: $unadmitted"
    }

    Assert-Equal -Actual $ipc.schemaVersion -Expected 1 -Message "Desktop IPC contract should be schema v1."
    Assert-Equal -Actual $ipc.transport.kind -Expected "stdio-json-lines" -Message "Desktop IPC should use private stdio JSON Lines."
    Assert-True -Condition (-not $ipc.transport.listeningSocket) -Message "Desktop IPC must not listen on a socket."
    Assert-True -Condition (-not $ipc.transport.remoteContentAllowed) -Message "Desktop IPC must not allow remote content."
    Assert-Equal -Actual $ipc.transport.maxMessageBytes -Expected 1048576 -Message "Desktop IPC should bound message size."
    Assert-True -Condition (-not $ipc.request.additionalProperties) -Message "Desktop requests should reject extra properties."
    foreach ($field in @("command", "shell", "executable", "program", "argv", "cwd", "rawPath", "url", "endpoint")) {
        Assert-True -Condition ($ipc.request.forbiddenProperties -contains $field) -Message "Desktop IPC should forbid renderer field: $field"
    }
    Assert-True -Condition ($ipc.operationResolution.unknownIdsRejected) -Message "Desktop IPC should reject unknown operation ids."
    Assert-True -Condition ($ipc.operationResolution.workflowMustBeUiReady) -Message "Desktop IPC should require UI-ready workflows."
    Assert-True -Condition (-not $ipc.pathGrants.rawCanonicalRootReturnedToRendererByDefault) -Message "Desktop IPC should hide raw canonical paths by default."
    Assert-True -Condition ($ipc.approvals.defaultDeny) -Message "Desktop approvals should default deny."
    Assert-True -Condition (-not $ipc.privacy.persistMessagesByDefault) -Message "Desktop messages should not persist by default."

    Assert-Equal -Actual $policy.defaultDecision -Expected "deny" -Message "Desktop authority policy should default deny."
    Assert-True -Condition ($policy.contentPolicy.bundledLocalAssetsOnly) -Message "Desktop UI should load bundled local assets only."
    foreach ($property in @("remoteCapabilities", "genericShellPermission", "genericProcessPermission", "genericFilesystemPermission", "genericUrlOpenPermission", "listeningSocket")) {
        Assert-True -Condition (-not $policy.tauriAuthority.$property) -Message "Desktop authority should disable: $property"
    }
    Assert-Equal -Actual $policy.tauriAuthority.allowedRendererCommands.Count -Expected 7 -Message "Desktop renderer command allowlist should remain narrow."
    Assert-True -Condition (-not $policy.networkPolicy.telemetry -and -not $policy.networkPolicy.crashUpload) -Message "Desktop policy should disable telemetry and crash uploads."
    Assert-True -Condition (-not $policy.headlessSeparation.inheritsDesktopEvidence) -Message "Headless mode must not inherit desktop evidence."

    Assert-Equal -Actual $storage.schemaVersion -Expected 1 -Message "Desktop storage contract should be schema v1."
    Assert-True -Condition ($storage.resolutionRules.resolveWithNativePlatformApis) -Message "Desktop paths should use native platform resolution."
    Assert-True -Condition (-not $storage.resolutionRules.persistUnexpandedEnvironmentPaths) -Message "Desktop paths should not persist unresolved environment values."
    Assert-True -Condition ($storage.resolutionRules.managedDataBesideExecutable) -Message "Desktop managed data should remain beside the executable."
    Assert-True -Condition (-not $storage.resolutionRules.managedWritesOutsidePortableRootAllowed) -Message "Desktop managed writes outside the portable root must be forbidden."
    Assert-Equal -Actual $storage.resolutionRules.legacyExternalStorageAccess -Expected "cleanup-only" -Message "Legacy external storage must be cleanup-only."
    foreach ($platform in @("windows", "linux", "macos")) {
        $platformConfig = $storage.platforms.$platform
        foreach ($field in @("immutableApplication", "configuration", "state", "cache", "managedModels", "defaultArtifacts", "updateDownloads", "stagedVersions", "activationJournal", "credentials")) {
            Assert-True -Condition (-not [string]::IsNullOrWhiteSpace($platformConfig.$field)) -Message "Desktop storage should define $platform $field."
        }
    }
    foreach ($platform in @("windows", "linux", "macos")) {
        foreach ($field in @("immutableApplication", "configuration", "state", "cache", "managedModels", "defaultArtifacts", "updateDownloads", "stagedVersions", "activationJournal")) {
            Assert-True -Condition ($storage.platforms.$platform.$field -match "portable-install-root") -Message "$platform desktop storage should keep $field inside the portable root."
            Assert-True -Condition ($storage.platforms.$platform.$field -notmatch "(?i)AppData|Documents|UserProgramFiles|XDG_|NSApplication|NSCaches|NSDocument") -Message "$platform desktop storage should not use an external platform folder for $field."
        }
        Assert-Equal -Actual $storage.platforms.$platform.credentials -Expected "memory only; no persistent secret file" -Message "$platform desktop credentials should remain memory-only."
    }
    Assert-True -Condition ($storage.lifecycleRules.updateMustPreserve -contains "user-content" -and $storage.lifecycleRules.updateMustPreserve -contains "provider-data") -Message "Updates must preserve user and provider data."
    Assert-True -Condition ($storage.lifecycleRules.rollbackMustNotDowngradeUserDataWithoutCompatibleMigration) -Message "Rollback must protect user-data compatibility."

    Assert-Equal -Actual $update.schemaVersion -Expected 1 -Message "Core update manifest contract should be schema v1."
    Assert-True -Condition (-not $update.transport.movingBranchAllowed -and -not $update.transport.gitPullAllowed) -Message "Core updates should reject moving branches and git pull."
    Assert-Equal -Actual $update.transport.defaultUpdateMode -Expected "disabled" -Message "Automatic updates should default disabled."
    Assert-True -Condition ($update.manifest.releaseTagMustBeImmutable -and $update.manifest.releaseCommitMustBeFullSha) -Message "Update manifests should bind immutable releases and commits."
    foreach ($field in @("sizeBytes", "sha256", "signatureOrAttestation", "sbomUrl", "thirdPartyNoticesUrl")) {
        Assert-True -Condition ($update.asset.required -contains $field) -Message "Update assets should require $field."
    }
    Assert-True -Condition ($update.activation.atomic -and -not $update.activation.inPlaceOverwriteAllowed -and $update.activation.automaticRollbackOnHealthFailure) -Message "Core activation should be atomic, side-by-side, and rollback capable."
    Assert-True -Condition (-not $update.activation.userDataIncludedInEnginePackage -and -not $update.activation.modelsIncludedInEnginePackage) -Message "Core packages must exclude user data and models."
    Assert-True -Condition (-not $update.privacy.telemetry -and -not $update.privacy.updateCheckSendsHardwareProfile) -Message "Update checks should be telemetry-free and minimize data."

    foreach ($marker in @("renderer is untrusted input", "raw paths", "single-use", "Required Negative Tests", "headless-loopback")) {
        Assert-True -Condition ($contractDoc -match [regex]::Escape($marker)) -Message "Desktop IPC guide should retain marker: $marker"
    }
    $storageDoc = Get-Content -LiteralPath $storageDocPath -Raw
    foreach ($marker in @("immutable engine", "user-owned", "Haven42-Data", "cleanup flow", 'unattended `git pull`', "Atomically")) {
        Assert-True -Condition ($storageDoc -match [regex]::Escape($marker)) -Message "Desktop storage/update guide should retain marker: $marker"
    }
    Assert-True -Condition ($wikiMap -match "docs/desktop-runtime-dependency-evaluation\.md") -Message "Desktop dependency review should be mapped to the wiki."
    Assert-True -Condition ($wikiMap -match "docs/desktop-dependency-resolution-evidence\.md") -Message "Desktop dependency evidence should be mapped to the wiki."
    Assert-True -Condition ($wikiMap -match "docs/desktop-ipc-contract\.md") -Message "Desktop IPC guide should be mapped to the wiki."
    Assert-True -Condition ($wikiMap -match "docs/desktop-storage-and-updates\.md") -Message "Desktop storage/update guide should be mapped to the wiki."
}

Invoke-PackTest "desktop sidecar IPC policy rejects hostile messages" {
    $scriptPath = Join-Path $repoRoot "scripts/desktop-ipc-policy.py"
    $python = Get-Command python -ErrorAction SilentlyContinue
    if ($python) {
        $output = @(& $python.Source $scriptPath --self-test 2>&1)
    }
    else {
        $launcher = Get-Command py -ErrorAction SilentlyContinue
        Assert-True -Condition ($null -ne $launcher) -Message "Python 3 is required for the desktop IPC policy self-test."
        $output = @(& $launcher.Source -3 $scriptPath --self-test 2>&1)
    }
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Desktop IPC policy hostile self-test should pass."
    Assert-True -Condition (($output -join "`n") -match "passed: 46 cases") -Message "Desktop IPC policy should execute every hostile regression case."
}

Invoke-PackTest "native bridge authority model rejects hostile boundaries" {
    $contractPath = Join-Path $repoRoot "config/native-bridge-boundary-contract.json"
    $scriptPath = Join-Path $repoRoot "scripts/native-bridge-boundary-policy.py"
    $evidencePath = Join-Path $repoRoot "docs/native-bridge-boundary-evidence.md"
    $contract = Get-Content -LiteralPath $contractPath -Raw | ConvertFrom-Json
    Assert-Equal -Actual $contract.schemaVersion -Expected 1 -Message "Native bridge boundary should be schema v1."
    Assert-True -Condition (-not $contract.runtimeAdmitted -and $contract.defaultDecision -eq "deny") -Message "Native boundary model must remain default-deny and unadmitted."
    Assert-True -Condition (-not $contract.pathGrants.rawRendererPathAccepted -and -not $contract.pathGrants.networkPathAllowed -and -not $contract.pathGrants.symlinkOrReparseEscapeAllowed) -Message "Path grants must reject renderer paths, network roots, and escapes."
    Assert-True -Condition (-not $contract.approvalTokens.rememberApprovalAllowed -and $contract.approvalTokens.singleUse -and $contract.approvalTokens.nativeMemoryOnly) -Message "Approvals must be ephemeral and single use."
    Assert-True -Condition (-not $contract.sidecarLifecycle.rendererMaySelectBinary -and -not $contract.sidecarLifecycle.rendererMaySupplyArguments -and -not $contract.sidecarLifecycle.elevationAllowed) -Message "Renderer and elevation cannot control sidecar startup."
    Assert-True -Condition (-not $contract.sidecarLifecycle.listeningSocketAllowed -and -not $contract.sidecarLifecycle.unrelatedProcessTerminationAllowed) -Message "Sidecar must remain private and process-owned."
    Assert-True -Condition (-not $contract.privilegeBoundary.installService -and -not $contract.privilegeBoundary.modifyFirewall -and -not $contract.privilegeBoundary.modifyDrivers) -Message "Native model must reject privileged machine changes."
    Assert-True -Condition (-not $contract.promotion.policyModelPassesAsNativeEvidence -and $contract.promotion.requiresActualNativeBridgeTests) -Message "Policy evidence must not promote native runtime code."
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for native-boundary policy validation."
    $output = @(& $python.Source $scriptPath --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Native bridge boundary policy self-test should pass."
    Assert-True -Condition (($output -join "`n") -match "passed: 65 cases") -Message "Native bridge boundary policy should execute all 65 cases."
    Assert-Equal -Actual $contract.messageEnvelope.maximumUtf8Bytes -Expected 65536 -Message "Renderer envelopes must remain bounded."
    Assert-True -Condition ($contract.messageEnvelope.forbiddenPayloadKeys -contains "command") -Message "Renderer payloads must reject raw command authority."
    Assert-Equal -Actual $contract.messageEnvelope.operations."filesystem.write".approvalTokenId -Expected "required" -Message "Filesystem writes require an approval token."
    $evidence = Get-Content -LiteralPath $evidencePath -Raw
    Assert-True -Condition ($evidence -match "policy model passed; native runtime remains blocked and unadmitted") -Message "Evidence must preserve the non-admission decision."
    Assert-True -Condition ($evidence -match "does not prove Tauri command registration") -Message "Evidence must distinguish policy from native implementation."
    Assert-True -Condition ((Get-Content -LiteralPath (Join-Path $repoRoot "config/wiki-sync.tsv") -Raw) -match "docs/native-bridge-boundary-evidence\.md") -Message "Native boundary evidence should be mapped to the wiki."
    foreach ($runtimeFile in @("package.json", "package-lock.json", "Cargo.toml", "Cargo.lock", "tauri.conf.json")) {
        Assert-True -Condition (-not (Test-Path -LiteralPath (Join-Path $repoRoot $runtimeFile))) -Message "Blocked desktop runtime file must remain absent: $runtimeFile"
    }
}

Invoke-PackTest "qualification evidence recommendation and coding screens fail closed" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for qualification boundary tests."
    $tests = @(
        "test-alpha2-evidence-binding.py",
        "test-alpha2-evidence-freshness.py",
        "test-alpha2-hardware-qualification-evidence.py",
        "test-alpha2-hardware-report-preflight.py",
        "test-alpha2-amd-rx6800-windows-qualification-result.py",
        "test-alpha2-model-recommendation-matrix.py",
        "test-alpha2-model-recommendation-report.py",
        "test-alpha2-macos-model-qualification.py",
        "test-alpha2-macos-extension-plan.py",
        "test-alpha2-macos-attended-qualification.py",
        "test-alpha2-macos-development-update-lifecycle.py",
        "test-alpha2-macos-sign-and-notarize.py",
        "test-alpha2-macos-keychain-lifecycle.py",
        "test-alpha2-macos-llamacpp-lifecycle.py",
        "test-alpha2-macos-llamacpp-distribution.py",
        "test-alpha2-macos-mlx-lifecycle.py",
        "test-alpha2-macos-opencode-coding-screen.py",
        "test-alpha2-apple-m4-package-result.py",
        "test-alpha2-apple-m4-qualification-status.py",
        "test-alpha2-macos-model-power-cell.py",
        "test-alpha2-macos-idle-power-cell.py",
        "test-alpha2-macos-native-test-result.py",
        "test-alpha2-macos-model-soak.py",
        "test-model-coding-agent-history-audit.py",
        "test-model-coding-agent-screen.py",
        "test-summarize-alpha2-apple-m4-qualification.py",
        "test-summarize-alpha2-macos-model-qualification.py",
        "test-summarize-macos-powermetrics.py",
        "test-validate-alpha2-macos-model-qualification-result.py",
        "test-validate-alpha2-macos-opencode-coding-result.py",
        "test-validate-alpha2-macos-model-soak-result.py",
        "test-validate-alpha2-macos-power-result.py",
        "test-validate-alpha2-macos-keychain-lifecycle-result.py",
        "test-validate-alpha2-macos-attended-qualification-result.py",
        "test-validate-alpha2-macos-development-update-lifecycle-result.py",
        "test-validate-alpha2-macos-development-app-result.py",
        "test-validate-alpha2-macos-signing-result.py",
        "test-validate-alpha2-macos-llamacpp-distribution-result.py"
    )
    foreach ($test in $tests) {
        $result = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/$test"))
        Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Qualification boundary test should pass: $test. Output: $($result.Output)"
    }
    $wikiMap = Get-Content -LiteralPath (Join-Path $repoRoot "config/wiki-sync.tsv") -Raw
    foreach ($document in @(
        "docs/evidence-input-binding.md",
        "docs/hardware-qualification-evidence-template.md",
        "docs/hardware-qualification-publication-workflow.md",
        "docs/model-coding-agent-screen.md",
        "docs/model-recommendation-explanations.md"
    )) {
        Assert-True -Condition ($wikiMap -match [regex]::Escape($document)) -Message "Qualification boundary documentation should be mapped to the wiki: $document"
    }
}

Invoke-PackTest "core update policy fails closed before cryptographic admission" {
    $scriptPath = Join-Path $repoRoot "scripts/core-update-policy.ps1"
    $manifestPath = Join-Path $repoRoot "examples/fixtures/core-update-manifest.json"
    $packagePath = Join-Path $repoRoot "examples/fixtures/core-update-package.bin"
    $lifecycleScriptPath = Join-Path $repoRoot "scripts/core-update-lifecycle.ps1"
    $lifecycleFixturePath = Join-Path $repoRoot "examples/fixtures/core-update-lifecycle-request.json"
    $lifecycleContractPath = Join-Path $repoRoot "config/core-update-lifecycle-contract.json"
    $trustContractPath = Join-Path $repoRoot "config/core-update-trust-handoff-contract.json"
    $trustFixturePath = Join-Path $repoRoot "examples/fixtures/core-update-trust-receipt.json"
    $trustScriptPath = Join-Path $repoRoot "scripts/core-update-trust-handoff.py"
    $transitionContractPath = Join-Path $repoRoot "config/core-update-verifier-transition-contract.json"
    $transitionFixturePath = Join-Path $repoRoot "examples/fixtures/core-update-verifier-transition.json"
    $transitionScriptPath = Join-Path $repoRoot "scripts/core-update-verifier-transition.py"
    $lifecycleWrapperPaths = @(
        (Join-Path $repoRoot "scripts/core-update-lifecycle.shared.sh"),
        (Join-Path $repoRoot "scripts/core-update-lifecycle.linux.sh"),
        (Join-Path $repoRoot "scripts/core-update-lifecycle.macos.sh")
    )
    $result = (Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-ManifestPath", $manifestPath, "-PackagePath", $packagePath, "-HostOs", "windows", "-HostArchitecture", "x64", "-TargetTriple", "x86_64-pc-windows-msvc", "-CurrentVersion", "0.3.0", "-UpdaterVersion", "0.3.0", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $result.Status -Expected "verified-bytes-awaiting-cryptographic-attestation" -Message "Exact fixture bytes should pass local verification only."
    Assert-True -Condition ($result.BytesVerified -and -not $result.ManifestSignatureVerified -and -not $result.AssetAttestationVerified) -Message "Byte verification must not claim cryptographic admission."
    Assert-True -Condition (-not $result.CompatibilityPreflightComplete -and -not $result.OperatingSystemCompatibilityVerified) -Message "Static schema matching must not claim a completed native compatibility preflight."
    Assert-True -Condition (-not $result.ActivationAllowed -and -not $result.NetworkUsed -and -not $result.FilesWritten -and -not $result.UserDataTouched) -Message "The policy engine must not download, stage, activate, or touch user data."
    $wrongTarget = Invoke-CommandCapture -FilePath $scriptPath -Arguments @("-ManifestPath", $manifestPath, "-HostOs", "linux", "-HostArchitecture", "x64", "-TargetTriple", "x86_64-unknown-linux-gnu", "-CurrentVersion", "0.3.0", "-UpdaterVersion", "0.3.0", "-AsJson")
    Assert-True -Condition ($wrongTarget.ExitCode -ne 0) -Message "A host without exactly one matching asset must fail closed."
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for updater hostile tests."
    $hostileOutput = @(& $python.Source (Join-Path $repoRoot "scripts/core-update-policy.py") --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Core updater hostile self-test should pass."
    Assert-True -Condition (($hostileOutput -join "`n") -match "passed: 28 cases") -Message "Core updater should execute every hostile manifest and offline release-metadata regression case."

    $releaseMetadataPath = Join-Path $repoRoot "examples/fixtures/github-release-candidate.json"
    $releaseContractPath = Join-Path $repoRoot "config/core-update-check-contract.json"
    Assert-True -Condition ((Test-Path -LiteralPath $releaseMetadataPath -PathType Leaf) -and (Test-Path -LiteralPath $releaseContractPath -PathType Leaf)) -Message "Offline release-check contract and fixture should exist."
    $releaseOutput = @(& $python.Source (Join-Path $repoRoot "scripts/core-update-policy.py") --manifest-path $manifestPath --release-metadata-path $releaseMetadataPath --json 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Pinned local release metadata should pass the offline candidate check."
    $release = ($releaseOutput -join "`n") | ConvertFrom-Json
    Assert-Equal -Actual $release.Status -Expected "candidate-verified-offline" -Message "Offline update checks should report candidate status without admission."
    Assert-True -Condition (-not $release.NetworkUsed -and -not $release.DownloadAllowed -and -not $release.FilesWritten -and -not $release.ActivationAllowed) -Message "Offline update checks must not use the network, download, write, or activate."

    foreach ($path in @($lifecycleScriptPath, $lifecycleFixturePath, $lifecycleContractPath) + $lifecycleWrapperPaths) {
        Assert-True -Condition (Test-Path -LiteralPath $path -PathType Leaf) -Message "Offline lifecycle simulation asset should exist: $path"
    }
    $lifecycleContract = Get-Content -LiteralPath $lifecycleContractPath -Raw | ConvertFrom-Json
    Assert-True -Condition (-not $lifecycleContract.runtimeAdmitted -and -not $lifecycleContract.request.rawPathsAllowed -and -not $lifecycleContract.request.rawUrlsAllowed -and -not $lifecycleContract.request.commandsArgumentsOrEnvironmentAllowed -and -not $lifecycleContract.packageEvidence.scenarioInputsAreAuthoritativeEvidence) -Message "Lifecycle simulation must remain unadmitted, expose no raw authority, and never treat scenario booleans as evidence."
    $lifecycle = (Invoke-CommandCapture -FilePath $lifecycleScriptPath -Arguments @("-ScenarioPath", $lifecycleFixturePath, "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $lifecycle.Status -Expected "successful-update-plan" -Message "The valid fixture should produce a successful plan without activation."
    Assert-True -Condition (($lifecycle.WouldRetainVersions -join ",") -eq "0.4.0,0.3.0" -and ($lifecycle.WouldRemoveVersions -join ",") -eq "0.2.0") -Message "Retention planning should preserve the candidate and previous known-good version only."
    Assert-True -Condition (($lifecycle.Transitions -join ",") -match "compatibility-preflight-passed.*staged-health-passed.*post-health-passed.*cleanup-planned") -Message "Lifecycle simulation should model the complete healthy path."
    foreach ($property in @("ActivationAllowed", "MachineModificationAllowed", "NetworkUsed", "FilesWritten", "DownloadPerformed", "StagingPerformed", "ActivationPerformed", "RollbackPerformed", "CleanupPerformed", "InstallationPerformed", "ElevationRequested", "ServicesChanged", "DriversChanged", "FirewallChanged", "ProcessesTerminated", "UserDataTouched")) {
        Assert-True -Condition (-not $lifecycle.$property) -Message "Lifecycle simulation must keep $property false."
    }
    $lifecycleSelfTest = @(& $python.Source (Join-Path $repoRoot "scripts/core-update-lifecycle.py") --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Core update lifecycle hostile self-test should pass."
    Assert-True -Condition (($lifecycleSelfTest -join "`n") -match "passed: 45 cases") -Message "Lifecycle policy should execute all healthy, rollback, recovery, retention, disabled-mode, replay-defense, and hostile cases."
    foreach ($path in @($trustContractPath, $trustFixturePath, $trustScriptPath)) {
        Assert-True -Condition (Test-Path -LiteralPath $path -PathType Leaf) -Message "Update trust-handoff foundation should exist: $path"
    }
    $trustContract = Get-Content -LiteralPath $trustContractPath -Raw | ConvertFrom-Json
    Assert-True -Condition (-not $trustContract.runtimeAdmitted -and $trustContract.implementationStatus -eq "structural-admission-only" -and -not $trustContract.verification.scenarioValuesAreAuthoritativeEvidence) -Message "Verifier receipts must remain structural, untrusted, and runtime-unadmitted."
    $trustOutput = @(& $python.Source $trustScriptPath --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Core update trust-handoff hostile self-test should pass."
    Assert-True -Condition (($trustOutput -join "`n") -match "passed: 30 cases") -Message "Trust handoff should execute every identity, digest, expiry, replay, raw-value, and false-claim case."
    foreach ($path in @($transitionContractPath, $transitionFixturePath, $transitionScriptPath)) {
        Assert-True -Condition (Test-Path -LiteralPath $path -PathType Leaf) -Message "Verifier transition foundation should exist: $path"
    }
    $transitionContract = Get-Content -LiteralPath $transitionContractPath -Raw | ConvertFrom-Json
    Assert-True -Condition (-not $transitionContract.runtimeAdmitted -and $transitionContract.implementationStatus -eq "structural-transition-only" -and -not $transitionContract.authorization.scenarioClaimsAreAuthoritativeEvidence) -Message "Verifier transitions must remain structural, untrusted, and runtime-unadmitted."
    $transitionOutput = @(& $python.Source $transitionScriptPath --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Core update verifier-transition hostile self-test should pass."
    Assert-True -Condition (($transitionOutput -join "`n") -match "passed: 33 cases") -Message "Verifier transitions should cover registry continuity, root rotation, expiry, authorization claims, replay, and raw-value rejection."
}

Invoke-PackTest "workflow reliability threat model and data lifecycle fail closed" {
    $workflowContractPath = Join-Path $repoRoot "config/workflow-reliability-contract.json"
    $lifecycleContractPath = Join-Path $repoRoot "config/local-data-lifecycle-contract.json"
    $envelopePath = Join-Path $repoRoot "config/workflow-envelope-contract.json"
    $workflow = Get-Content -LiteralPath $workflowContractPath -Raw | ConvertFrom-Json
    $lifecycle = Get-Content -LiteralPath $lifecycleContractPath -Raw | ConvertFrom-Json
    $envelope = Get-Content -LiteralPath $envelopePath -Raw | ConvertFrom-Json
    Assert-True -Condition ($workflow.timeouts.requiredForExecution -and -not $workflow.cancellation.unrelatedProcessTerminationAllowed) -Message "Reliability must bound execution and preserve unrelated processes."
    Assert-True -Condition (-not $workflow.retries.writeOperationsRetryByDefault -and $workflow.idempotency.keyRequiredForRetriedEffects) -Message "Writes must not silently retry."
    Assert-True -Condition ($workflow.events.exactlyOneTerminalEvent -and -not $workflow.events.eventsAfterTerminalAllowed) -Message "Event streams must terminate exactly once."
    Assert-True -Condition (-not $workflow.resumability.default -and $workflow.resumability.resumeRequiresSameWorkflowVersionAndApprovalScope) -Message "Resume must be opt-in and approval-bound."
    Assert-True -Condition ($lifecycle.deletion.preexistingModelsNeverDeletedByCleanup -and $lifecycle.deletion.failedOperationCleanupLimitedToRunOwnedData) -Message "Cleanup must preserve preexisting data."
    Assert-True -Condition (-not $lifecycle.defaults.telemetry -and -not $lifecycle.defaults.rawPromptPersistence -and $lifecycle.export.secretsExcluded) -Message "Local data defaults must minimize persistence."
    Assert-Equal -Actual $envelope.reliabilityExtension.contract -Expected "config/workflow-reliability-contract.json" -Message "Workflow envelope should name its reliability extension."
    foreach ($path in @("docs/workflow-reliability.md", "docs/security-threat-model.md", "docs/local-data-lifecycle.md")) {
        $fullPath = Join-Path $repoRoot $path
        Assert-True -Condition ((Get-Content -LiteralPath $fullPath -Raw).Length -gt 500) -Message "Reliability and security documentation should be substantive: $path"
    }
    $wikiMap = Get-Content -LiteralPath (Join-Path $repoRoot "config/wiki-sync.tsv") -Raw
    foreach ($mapping in @("docs/workflow-reliability.md", "docs/security-threat-model.md", "docs/local-data-lifecycle.md", "examples/laguna-xs-2.1-validation.md")) {
        Assert-True -Condition ($wikiMap -match [regex]::Escape($mapping)) -Message "New evidence and policy documentation should be mapped to the wiki."
    }
}

Invoke-PackTest "provider performance evidence and capacity preflight fail closed" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 should be available for policy validation."
    $evidenceValidator = Join-Path $repoRoot "scripts/validate-model-performance-evidence.py"
    $evidenceFixture = Join-Path $repoRoot "examples/fixtures/model-performance-evidence.json"
    $capacityScript = Join-Path $repoRoot "scripts/runtime-capacity-preflight.ps1"
    $capacityFixture = Join-Path $repoRoot "examples/fixtures/runtime-capacity-profile.json"
    $providerConformanceSecurityTests = Join-Path $repoRoot "scripts/test-provider-conformance-security.py"
    $contractPaths = @("config/provider-conformance-contract.json", "config/model-performance-evidence-contract.json", "config/runtime-capacity-contract.json") | ForEach-Object { Join-Path $repoRoot $_ }
    foreach ($path in @($evidenceValidator, $evidenceFixture, $capacityScript, $capacityFixture, $providerConformanceSecurityTests) + $contractPaths) {
        Assert-True -Condition (Test-Path -LiteralPath $path -PathType Leaf) -Message "Provider evidence foundation should exist: $path"
    }
    & $python.Source $evidenceValidator --evidence-path $evidenceFixture *> $null
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Sanitized exact-cell performance evidence should validate."
    $ready = (Invoke-CommandCapture -FilePath $capacityScript -Arguments @("-ProfilePath", $capacityFixture, "-RequiredAcceleratorMiB", "8000", "-RequiredSystemMiB", "8000", "-RequiredDiskMiB", "8000", "-ReserveMiB", "1000", "-AsJson")).Output | ConvertFrom-Json
    Assert-Equal -Actual $ready.Decision -Expected "ready" -Message "Fixture with measured headroom should pass."
    Assert-True -Condition (-not $ready.NetworkUsed -and -not $ready.FilesWritten -and -not $ready.ProcessesTerminated -and -not $ready.DriverOrServiceChanged) -Message "Capacity preflight should have no machine effects."
    $tooLarge = Invoke-CommandCapture -FilePath $capacityScript -Arguments @("-ProfilePath", $capacityFixture, "-RequiredAcceleratorMiB", "16000", "-RequiredSystemMiB", "8000", "-RequiredDiskMiB", "8000", "-ReserveMiB", "1000", "-AsJson")
    Assert-True -Condition ($tooLarge.ExitCode -ne 0 -and $tooLarge.Output -match 'insufficient-capacity') -Message "Insufficient accelerator headroom should fail closed."
    $providerSecurityResult = Invoke-NativeCapture -FilePath $python.Source -Arguments @($providerConformanceSecurityTests)
    Assert-Equal -Actual $providerSecurityResult.ExitCode -Expected 0 -Message "Provider conformance cleanup security tests should pass. Output: $($providerSecurityResult.Output)"
    Assert-True -Condition ($providerSecurityResult.Output -match "Ran 3 tests") -Message "Provider cleanup security coverage should exercise all three cases."
}

Invoke-PackTest "product UI first slice is registry-backed and fail closed" {
    $uiPath = Join-Path $repoRoot "config/ui-navigation-contract.json"
    $onboardingPath = Join-Path $repoRoot "config/progressive-onboarding-contract.json"
    $settingSchemaPath = Join-Path $repoRoot "config/onboarding-setting-schemas.json"
    $builderPath = Join-Path $repoRoot "scripts/build-ui-view-model.py"
    $evaluatorPath = Join-Path $repoRoot "scripts/evaluate-onboarding-configuration.py"
    $docPath = Join-Path $repoRoot "docs/product-ui-first-slice.md"
    $ui = Get-Content -LiteralPath $uiPath -Raw | ConvertFrom-Json
    $onboarding = Get-Content -LiteralPath $onboardingPath -Raw | ConvertFrom-Json
    $settingSchemas = Get-Content -LiteralPath $settingSchemaPath -Raw | ConvertFrom-Json
    $capabilities = Get-Content -LiteralPath (Join-Path $repoRoot "config/capabilities.json") -Raw | ConvertFrom-Json
    $workflows = Get-Content -LiteralPath (Join-Path $repoRoot "config/workflows.json") -Raw | ConvertFrom-Json
    Assert-Equal -Actual $ui.schemaVersion -Expected 1 -Message "UI navigation should be schema v1."
    Assert-True -Condition (-not $ui.runtimeAdmitted -and -not $ui.principles.rendererIsExecutionAuthority -and -not $ui.principles.remoteContentAllowed) -Message "The UI contract must not claim runtime admission or renderer authority."
    Assert-True -Condition (-not $ui.firstRun.networkProbeByDefault -and -not $ui.firstRun.installsSoftwareByDefault -and -not $ui.firstRun.downloadsModelsByDefault) -Message "First run must be offline and non-installing by default."
    Assert-True -Condition ((@($ui.shell.primaryNavigation) -join ',') -eq 'home,chat,software,images,models,system,about' -and @($ui.routes | Where-Object { $_.id -eq 'about' -and $_.kind -eq 'information' }).Count -eq 1) -Message "Primary navigation should expose one non-executable About route."
    Assert-Equal -Actual $onboarding.schemaVersion -Expected 1 -Message "Progressive onboarding should be schema v1."
    Assert-True -Condition (-not $onboarding.runtimeAdmitted -and -not $onboarding.stateDerivation.rendererMaySelectState) -Message "Onboarding must not admit runtime or renderer-selected evidence state."
    Assert-True -Condition ((@($onboarding.choices.id) -join ',') -eq 'guided-setup,existing-setup,not-now') -Message "Every configurable capability should expose guided, existing, and not-now choices."
    Assert-True -Condition ($onboarding.choices[0].advancedSettingsAvailable -and $onboarding.choices[1].advancedSettingsAvailable -and -not $onboarding.choices[2].advancedSettingsAvailable) -Message "Both active setup paths should expose advanced settings while not-now remains effect-free."
    Assert-True -Condition ((@($onboarding.configurationStates.id) -join ',') -eq 'validated,customized,unverified,blocked') -Message "Onboarding should expose the agreed evidence states."
    Assert-True -Condition (-not $onboarding.advancedSettings.rawArbitraryCommandOrFlagEntryAllowed) -Message "Advanced setup cannot expose arbitrary commands or flags."
    Assert-True -Condition (-not $settingSchemas.runtimeAdmitted -and $settingSchemas.defaultDecision -eq "blocked") -Message "Capability setting schemas must remain runtime-disabled and default-deny."
    Assert-True -Condition ((@($settingSchemas.domains.id) -join ',') -eq 'text-providers,engineering-agent-surfaces,image-generation,audio-generation,video-generation,model-management,inference-engines,storage-updates') -Message "Capability-specific setting domains should be complete and ordered."
    foreach ($property in @('unknownFieldsAllowed','rawEndpointsAllowed','rawFilesystemPathsAllowed','plaintextCredentialsAllowed','commandsExecutablesArgumentsOrEnvironmentAllowed','rendererSuppliedEvidenceOrApprovalAllowed')) {
        Assert-True -Condition (-not $settingSchemas.rendererInputPolicy.$property) -Message "Renderer authority must remain denied: $property"
    }
    Assert-True -Condition (-not $ui.approvalReview.rememberApprovalAllowed -and -not $ui.approvalReview.approvalTokenVisibleToRenderer) -Message "UI approvals must be nonpersistent and opaque."
    $capabilityIds = @($capabilities.capabilities.id)
    $workflowById = @{}
    foreach ($workflow in $workflows.workflows) { $workflowById[$workflow.id] = $workflow }
    foreach ($action in $ui.homeActions) {
        if ($action.operationKind -eq "capability") {
            Assert-True -Condition ($capabilityIds -contains $action.operationId) -Message "UI home actions must reference registered capabilities: $($action.operationId)"
        } else {
            Assert-True -Condition ($workflowById.ContainsKey($action.operationId) -and $workflowById[$action.operationId].uiReady) -Message "UI home actions must reference UI-ready workflows: $($action.operationId)"
        }
    }
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for UI view-model validation."
    $selfTest = @(& $python.Source $builderPath --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "UI view-model self-test should pass."
    Assert-True -Condition (($selfTest -join "`n") -match "5 cases") -Message "UI view-model should exercise all fail-closed cases."
    $policySelfTest = @(& $python.Source $evaluatorPath --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Onboarding setting policy self-test should pass."
    Assert-True -Condition (($policySelfTest -join "`n") -match "11 cases") -Message "Onboarding setting policy should cover hostile and bounded cases."
    $decisionText = @(& $python.Source $evaluatorPath --request-path (Join-Path $repoRoot "examples/fixtures/onboarding-settings-request.json") --admission-path (Join-Path $repoRoot "examples/fixtures/onboarding-trusted-admission.json") --json 2>&1) -join "`n"
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Sanitized bounded onboarding fixture should pass policy."
    $decision = $decisionText | ConvertFrom-Json
    Assert-Equal -Actual $decision.configurationState -Expected "customized" -Message "Bounded advanced settings should produce customized state."
    Assert-True -Condition ($decision.executionAllowed -and -not (@($decision.effects.psobject.Properties.Value) -contains $true)) -Message "Policy decision may permit the later execution phase but must itself have no effects."
    Assert-True -Condition ($decisionText -notmatch 'fixture-exact-image-profile|ref:|grant:|secret:') -Message "Policy output must not return trusted profile or sensitive reference values."
    $modelText = @(& $python.Source $builderPath --platform windows 2>&1) -join "`n"
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "UI view model should build without network or runtime dependencies."
    $model = $modelText | ConvertFrom-Json
    Assert-Equal -Actual $model.initialRouteId -Expected "welcome" -Message "Incomplete first run should begin at Welcome."
    Assert-True -Condition (-not $model.executionEnabled -and -not $model.runtimeAdmitted) -Message "The nonvisual skeleton must not enable execution."
    Assert-True -Condition ((@($model.onboarding.choices.id) -join ',') -eq 'guided-setup,existing-setup,not-now') -Message "Renderer-safe state should expose the shared onboarding choices."
    Assert-Equal -Actual @($model.onboarding.settingDomains).Count -Expected 8 -Message "Renderer-safe state should expose all capability setting definitions."
    Assert-True -Condition ($modelText -notmatch 'entryPoints|127\.0\.0\.1|192\.168\.|approvalTokenId') -Message "Renderer-safe UI state must exclude executable paths, endpoints, and approval tokens."
    Assert-True -Condition ((Get-Content -LiteralPath $docPath -Raw) -match "What do you want to do\?") -Message "The first-slice guide should document the agreed home experience."
    Assert-True -Condition ((Get-Content -LiteralPath (Join-Path $repoRoot "docs/progressive-onboarding.md") -Raw) -match "Advanced mode is control, not a bypass") -Message "Progressive onboarding docs should preserve advanced-mode safety."
    Assert-True -Condition ((Get-Content -LiteralPath (Join-Path $repoRoot "config/wiki-sync.tsv") -Raw) -match "docs/product-ui-first-slice\.md") -Message "The product UI guide should be mapped to the wiki."
}

Invoke-PackTest "local web text tools are loopback-only and unload models" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for local-web validation."
    $testPath = Join-Path $repoRoot "scripts/test-haven42-web.py"
    $policyPath = Join-Path $repoRoot "config/local-web-runtime-policy.json"
    $portablePolicyPath = Join-Path $repoRoot "config/portable-development-package-contract.json"
    $recommendationPath = Join-Path $repoRoot "config/text-capability-model-recommendations.json"
    $lexicalContractPath = Join-Path $repoRoot "config/lexical-retrieval-contract.json"
    $researchContractPath = Join-Path $repoRoot "config/web-research-contract.json"
    $docPath = Join-Path $repoRoot "docs/local-web-mvp.md"
    foreach ($path in @($testPath, $policyPath, $portablePolicyPath, $recommendationPath, $lexicalContractPath, $researchContractPath, $docPath, (Join-Path $repoRoot "scripts/model_catalog_search.py"), (Join-Path $repoRoot "web/server.py"), (Join-Path $repoRoot "web/static/index.html"), (Join-Path $repoRoot "web/static/app.js"), (Join-Path $repoRoot "web/static/styles.css"))) {
        Assert-True -Condition (Test-Path -LiteralPath $path -PathType Leaf) -Message "Local-web MVP file should exist: $path"
    }
    # Windows PowerShell 5.1 can promote a Python child's redirected stderr
    # records before Invoke-NativeCapture can report the complete traceback.
    # Run this long child suite through cmd so output remains plain text and
    # the native exit code remains the only pass/fail signal.
    $pythonCommand = '"{0}" "{1}"' -f $python.Source, $testPath
    $result = Invoke-NativeCapture -FilePath "cmd.exe" -Arguments @("/d", "/s", "/c", $pythonCommand)
    Assert-Equal -Actual $result.ExitCode -Expected 0 -Message "Local-web offline integration test should pass. Output: $($result.Output)"
    $localWebResult = $result.Output
    $localWebCoverage = [regex]::Match(
        $localWebResult,
        "local-web self-test passed: (?<count>\d+) security and behavior checks"
    )
    Assert-True -Condition $localWebCoverage.Success -Message "Local-web integration coverage should report its completed security and behavior checks."
    Assert-True -Condition ([int]$localWebCoverage.Groups["count"].Value -ge 318) -Message "Local-web integration coverage must not fall below the admitted 318-check security baseline."
    $policy = Get-Content -LiteralPath $policyPath -Raw | ConvertFrom-Json
    $portablePolicy = Get-Content -LiteralPath $portablePolicyPath -Raw | ConvertFrom-Json
    $lexicalContract = Get-Content -LiteralPath $lexicalContractPath -Raw | ConvertFrom-Json
    $researchContract = Get-Content -LiteralPath $researchContractPath -Raw | ConvertFrom-Json
    Assert-Equal -Actual $policy.runtimeId -Expected "haven42.local-web" -Message "Local-web runtime identity should be stable."
    Assert-True -Condition ($policy.implementationStatus -eq "text-tools-workflow-planning-and-promoted-image-admitted" -and -not $policy.bind.remoteBindAllowed) -Message "The admitted text, plan-only workflow, and promoted-image runtime must remain loopback-bound."
    Assert-True -Condition ($policy.softwareWorkflows.executionMode -eq "plan-only" -and -not $policy.softwareWorkflows.rendererArgumentsAllowed -and -not $policy.softwareWorkflows.processStartAllowed) -Message "Software workflows must remain plan-only and unable to start processes."
    Assert-True -Condition ($policy.images.admittedProfile -eq "linux-comfyui-sdxl-promoted" -and $policy.images.endpointTrustScope -eq "loopback" -and -not $policy.images.customNodesAllowed -and -not $policy.images.localFileWritesAllowed) -Message "The promoted image flow must remain the exact loopback, built-in, browser-memory profile."
    Assert-True -Condition (-not $policy.browser.remoteAssetsAllowed -and -not $policy.browser.telemetryAllowed -and $policy.browser.csrfTokenRequiredForEffects -and $policy.browser.automaticLaunchUrlScope -eq "ipv4-loopback-http-origin-only" -and -not $policy.browser.environmentOverrideAllowed -and -not $policy.browser.shellLaunchAllowed) -Message "Browser security and automatic launch should remain local and default-deny."
    Assert-Equal -Actual (($policy.browser.fixedExternalNavigationUrls) -join ",") -Expected "https://github.com/hysel/haven-42/issues/new?template=alpha-bug-report.yml,https://github.com/ollama/ollama/releases,https://ollama.com/download/windows,https://ollama.com/download/linux,https://ollama.com/download/mac" -Message "External navigation must remain fixed to the problem form and official Ollama release and download instructions."
    Assert-True -Condition ($policy.browser.fixedExternalNavigationRequiresExplicitClick -and -not $policy.browser.rendererSuppliedExternalNavigationAllowed) -Message "External navigation must require an explicit click and reject renderer-supplied URLs."
    Assert-True -Condition ($portablePolicy.security.browserUrlIsEngineConstructedLoopbackOnly -and -not $portablePolicy.security.browserEnvironmentOverrideAllowed -and -not $portablePolicy.security.browserLaunchShellAllowed -and $portablePolicy.security.browserLaunchSuccessRequiresZeroExitOrRunningProcess -and $portablePolicy.security.browserLaunchFailureMode -eq "print-loopback-url-and-continue") -Message "Portable browser launch must use only the engine loopback URL, confirm launcher success, and fail safely."
    Assert-True -Condition ($portablePolicy.security.exactRuntimeComponentFileCoverageRequired -and $portablePolicy.security.unknownRuntimeComponentFilesRejected -and -not $portablePolicy.security.windowsApplicationLocalApiSetOrUcrtAllowed -and $portablePolicy.security.windowsVisualCppRuntimeExactHashesRequired -and -not $portablePolicy.security.pyinstallerHostPathInheritanceAllowed -and -not $portablePolicy.security.pyinstallerUserCacheAllowed -and $portablePolicy.security.buildOutputsRestrictedToRepositoryDist -and -not $portablePolicy.security.packageLinksMayEscapeBundle -and $portablePolicy.security.runtimeRedistributionClearanceRequiredForProduction -and $portablePolicy.security.distributionEvidenceEmbeddedInExtractedPackage -and $portablePolicy.security.distributionEvidenceRequiresExactHashes -and $portablePolicy.security.distributionEvidenceExcludedFromSigningScope) -Message "Portable evidence must cover every runtime file, keep build cache and outputs inside the ignored repository build tree, reject escaping package links, embed exact non-signable distribution evidence, reject host-derived Windows runtime inputs, and keep redistribution clearance as a production gate."
    Assert-True -Condition ($portablePolicy.supplyChainEvidence -contains "runtime-component-inventory.json") -Message "Portable evidence must include the exact runtime component inventory."
    Assert-True -Condition ($portablePolicy.macosDevelopmentAppWrapper.status -eq "unsigned-development-only" -and $portablePolicy.macosDevelopmentAppWrapper.bundleIdentifier -eq "org.haven42.desktop" -and $portablePolicy.macosDevelopmentAppWrapper.bundleShortVersion -eq "0.4.0" -and $portablePolicy.macosDevelopmentAppWrapper.alpha2BundleVersion -eq "0.4.2" -and $portablePolicy.macosDevelopmentAppWrapper.multipleInstancesProhibited -and $portablePolicy.macosDevelopmentAppWrapper.browserHostedBackgroundApp -and $portablePolicy.macosDevelopmentAppWrapper.embeddedPythonRuntimeRequired -and -not $portablePolicy.macosDevelopmentAppWrapper.globalPythonRequired -and $portablePolicy.macosDevelopmentAppWrapper.exactFileInventoryRequired -and $portablePolicy.macosDevelopmentAppWrapper.archiveChecksumRequired -and -not $portablePolicy.macosDevelopmentAppWrapper.developerIdSigned -and -not $portablePolicy.macosDevelopmentAppWrapper.notarized -and -not $portablePolicy.macosDevelopmentAppWrapper.gatekeeperAdmissionClaimed -and -not $portablePolicy.macosDevelopmentAppWrapper.publicDistributionAllowed) -Message "The macOS Finder wrapper must remain single-instance, browser-hosted, self-contained, exact-inventory, valid-versioned, and development-only without platform-trust claims."
    Assert-True -Condition ($portablePolicy.supplyChainEvidence -contains "CPYTHON-3.14.6-LICENSE.txt" -and $portablePolicy.supplyChainEvidence -contains "APACHE-2.0.txt" -and $portablePolicy.supplyChainEvidence -contains "LIBFFI-3.4.4-LICENSE.txt" -and $portablePolicy.supplyChainEvidence -contains "OLLAMA-MIT-LICENSE.txt") -Message "Portable evidence must include hash-verified CPython, Apache, libffi, and Ollama license texts."
    $embeddedEvidence = @($portablePolicy.embeddedDistributionEvidence)
    Assert-True -Condition ($embeddedEvidence.Count -eq 6 -and $embeddedEvidence -contains "LICENSE.txt" -and $embeddedEvidence -contains "THIRD-PARTY-NOTICES.txt" -and $embeddedEvidence -contains "licenses/APACHE-2.0.txt" -and $embeddedEvidence -contains "licenses/CPYTHON-3.14.6-LICENSE.txt" -and $embeddedEvidence -contains "licenses/LIBFFI-3.4.4-LICENSE.txt" -and $embeddedEvidence -contains "licenses/OLLAMA-MIT-LICENSE.txt") -Message "Portable packages must embed the exact six-file distribution-evidence set."
    Assert-Equal -Actual (($portablePolicy.security.browserLaunchExecutables.linux) -join ",") -Expected "/usr/bin/gio,/usr/bin/xdg-open" -Message "Linux browser launchers must remain fixed and allowlisted."
    Assert-Equal -Actual (($portablePolicy.security.linuxBrowserApplicationDataDirectories) -join ",") -Expected "/var/lib/flatpak/exports/share,/var/lib/snapd/desktop,/usr/local/share,/usr/share" -Message "Linux browser application discovery must use only fixed system-owned Flatpak, Snap, and base-system data directories."
    Assert-True -Condition (-not $portablePolicy.security.linuxBrowserApplicationDataDirectoriesInherited) -Message "Linux browser application discovery must not inherit caller-controlled XDG_DATA_DIRS."
    Assert-True -Condition ($policy.text.modelResidency -eq "bounded-idle-timeout" -and $policy.text.defaultIdleUnloadSeconds -eq 300 -and $policy.text.unloadOnFailure -and $policy.text.unloadOnShutdown -and $policy.text.unloadOnNewTask) -Message "Model cleanup should balance bounded reuse with mandatory lifecycle cleanup."
    Assert-True -Condition (-not $policy.text.automaticUnknownModelSelectionAllowed -and $policy.text.missingModelDownloadsAllowed -and $policy.text.modelDownloads -eq "explicit-user-approval-only" -and $policy.text.recommendationAuthority -eq "server-owned-static-catalog") -Message "Automatic model choice must stay engine-owned and evidence-ranked while manually reviewed downloads remain available."
    Assert-True -Condition ($policy.modelDiscovery.explicitOnlineConsentRequired -and -not $policy.modelDiscovery.redirectsAllowed -and -not $policy.modelDiscovery.automaticDownloadsAllowed -and $policy.modelDiscovery.pullApiAllowed -and $policy.modelDiscovery.explicitInstallApprovalRequired -and $policy.modelDiscovery.installCandidateMustComeFromCurrentSessionSearch -and $policy.modelDiscovery.providerCatalogVerificationRequiredAfterPull -and $policy.modelDiscovery.automaticSelectionAfterInstallAllowed -and $policy.modelDiscovery.evidenceUse -eq "recommendation-and-labeling-only" -and $policy.modelDiscovery.unknownHardwareFit -eq "allow-after-user-approval" -and $policy.modelDiscovery.knownIncompatibleHardwareFit -eq "block-before-download" -and -not $policy.modelDiscovery.commandExecutionAllowed) -Message "Public model discovery must stay explicit and fixed-origin; pulls require one-time approval and only known hardware incompatibility blocks download."
    Assert-True -Condition ($lexicalContract.status -eq "offline-engine-implemented-not-runtime-admitted" -and -not $lexicalContract.activation.runtimeRouteAllowed -and -not $lexicalContract.activation.uiControlAllowed -and -not $lexicalContract.activation.providerPayloadAllowed -and -not $lexicalContract.inputBoundary.filesystemPathsAllowed -and -not $lexicalContract.determinism.semanticEmbeddingsAllowed -and -not $lexicalContract.lifecycle.persistentIndexAllowed) -Message "Lexical retrieval must remain an inactive, memory-only, path-free, non-embedding engine."
    $lexicalOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-memory-lexical-retrieval.py"))
    Assert-Equal -Actual $lexicalOutput.ExitCode -Expected 0 -Message "Memory-only lexical retrieval hostile tests should pass. Output: $($lexicalOutput.Output)"
    Assert-True -Condition ($lexicalOutput.Output -match "62 deterministic, hostile, and lifecycle checks") -Message "Memory-only lexical retrieval coverage should disclose source/chunk accounting, duplicate handling, cleanup, and each bounded-result truncation cause."
    $retrievalExpansionOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-retrieval-expansion-foundations.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Inactive retrieval-expansion foundation tests should pass. Output: $($retrievalExpansionOutput -join ' ')"
    Assert-True -Condition (($retrievalExpansionOutput -join "`n") -match "27 inactive-boundary checks") -Message "Embedding and persistent-library preparation must stay unselected, download-free, inactive, and package-excluded."
    $toolTransportOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-structured-tool-transport.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Structured tool-transport security tests should pass. Output: $($toolTransportOutput -join ' ')"
    Assert-True -Condition (($toolTransportOutput -join "`n") -match "62 effect-free security checks") -Message "Structured tool transport must validate the exact final Ollama envelope, remain raw-JSON, allowlisted, effect free, package-excluded, and unable to grant runtime or execution authority."
    $toolLiveHarnessOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-structured-tool-live-validation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Structured tool live-harness security tests should pass. Output: $($toolLiveHarnessOutput -join ' ')"
    Assert-True -Condition (($toolLiveHarnessOutput -join "`n") -match "15 offline security checks") -Message "The live harness must require explicit activation, retain only sanitized evidence, avoid downloads, and unload tested models."
    $linuxIsolationProbeOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-linux-parser-isolation-probe.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Linux parser-isolation probe security tests should pass. Output: $($linuxIsolationProbeOutput -join ' ')"
    Assert-True -Condition (($linuxIsolationProbeOutput -join "`n") -match "19 offline security checks") -Message "The Linux probe must distinguish native Linux from WSL2 and never promote availability into implementation or admission."
    $sourceReviewOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-source-attachment-review-fixtures.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Source-attachment review fixtures should be generated safely. Output: $($sourceReviewOutput -join ' ')"
    Assert-True -Condition (($sourceReviewOutput -join "`n") -match "25 checks") -Message "Source-attachment review fixture coverage should remain complete."
    Assert-True -Condition ($researchContract.status -eq "owner-approved-manual-fixed-provider-runtime" -and $researchContract.activation.runtimeRouteAllowed -and $researchContract.activation.uiControlAllowed -and $researchContract.activation.networkAllowed -and $researchContract.activation.dnsResolutionAllowed -and $researchContract.activation.urlFetchAllowed -and $researchContract.activation.fixedWikipediaProviderOnly -and $researchContract.activation.pageRetrievalAllowed -and $researchContract.activation.packageAdmissionAllowed -and -not $researchContract.activation.modelToolAllowed -and -not $researchContract.activation.automaticFollowUpAllowed -and -not $researchContract.activation.activeNavigationAllowed -and -not $researchContract.activation.persistenceAllowed -and -not $researchContract.activation.browserAutomationAllowed -and -not $researchContract.activation.pageExecutionAllowed -and -not $researchContract.activation.downloadAllowed) -Message "Controlled web research must admit only the manual fixed-Wikipedia query/page runtime while denying model tools, autonomous follow-up, active navigation, persistence, browser automation, page execution, and downloads."
    Assert-True -Condition ($policy.readiness.explicitUserActionRequired -and $policy.readiness.registeredReadOnlyProbesOnly -and -not $policy.readiness.rendererHardwareFactsAccepted -and -not $policy.readiness.setupPlansMayInstall) -Message "Readiness scanning and setup planning must remain explicit, engine-owned, and effect free."
    Assert-Equal -Actual (($policy.text.capabilityIds | Sort-Object) -join ",") -Expected "content.summarize,content.write,general.chat" -Message "Only the three admitted local text capabilities should be exposed."
    foreach ($wrapper in @("scripts/start-haven42-web.ps1", "scripts/start-haven42-web.linux.sh", "scripts/start-haven42-web.macos.sh", "scripts/start-haven42-web.shared.sh")) {
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $wrapper) -PathType Leaf) -Message "Cross-platform local-web launcher should exist: $wrapper"
    }
    $windowsLauncher = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/start-haven42-web.ps1") -Raw
    $sharedLauncher = Get-Content -LiteralPath (Join-Path $repoRoot "scripts/start-haven42-web.shared.sh") -Raw
    Assert-True -Condition ($windowsLauncher -match "Resolve-Python3Command" -and $windowsLauncher -match "sys\.version_info\.major" -and $windowsLauncher -match '@\{ Name = "py"; Prefix = @\("-3"\) \}') -Message "Windows launcher should execute-probe python3, python, and py -3 candidates."
    Assert-True -Condition ($sharedLauncher -match "python3 -c" -and $sharedLauncher -match "python -c" -and $sharedLauncher -match "py -3 -c" -and $sharedLauncher -match "sys\.version_info\.major") -Message "Shared launcher should reject stale Python command aliases before selection."
    $html = Get-Content -LiteralPath (Join-Path $repoRoot "web/static/index.html") -Raw
    $styles = Get-Content -LiteralPath (Join-Path $repoRoot "web/static/styles.css") -Raw
    $assets = $html + (Get-Content -LiteralPath (Join-Path $repoRoot "web/static/app.js") -Raw)
    $writingDoc = Get-Content -LiteralPath (Join-Path $repoRoot "docs/writing-model-evaluation.md") -Raw
    $blindEvidence = Get-Content -LiteralPath (Join-Path $repoRoot "examples/blind-writing-quality-review.md") -Raw
    $wikiMap = Get-Content -LiteralPath (Join-Path $repoRoot "config/wiki-sync.tsv") -Raw
    $externalLinks = [regex]::Matches($assets, '(?i)href\s*=\s*["'']https?://[^"'']+["'']')
    Assert-True -Condition ($assets -notmatch '(?i)src\s*=\s*["'']https?://|fetch\(\s*["'']https?://' -and $assets -notmatch 'innerHTML') -Message "Web assets must not load remote content or inject HTML."
    $allowedExternalLinks = @(
        'href="https://github.com/hysel/haven-42/issues/new?template=alpha-bug-report.yml"',
        'href="https://github.com/ollama/ollama/releases"',
        'href = "https://ollama.com/download/mac"'
    )
    $observedExternalLinks = @($externalLinks | ForEach-Object Value | Sort-Object)
    Assert-True -Condition ($externalLinks.Count -eq 3 -and (($observedExternalLinks -join "`n") -eq (($allowedExternalLinks | Sort-Object) -join "`n"))) -Message "Static remote navigation must be limited to the fixed issue form and official Ollama release and macOS download pages."
    Assert-True -Condition ($assets -match '"https://ollama\.com/download/linux"' -and $assets -match '"https://ollama\.com/download/windows"' -and $assets -match '"https://ollama\.com/download/mac"') -Message "Manual runtime guidance must choose only the official Ollama download for the detected platform."
    Assert-True -Condition ($html.IndexOf('id="text-panel"') -lt $html.IndexOf('id="connection-panel"') -and $html -match 'interaction-grid' -and $html -match 'configuration-column') -Message "Chat should be the primary interaction before the compact configuration column."
    Assert-True -Condition ($styles -match '(?s)\.rail\s*\{.*?position:\s*sticky' -and $styles -match '(?s)\.configuration-column\s*\{.*?position:\s*sticky' -and $styles -notmatch '4\.5rem') -Message "Navigation and configuration should stay visible without the oversized hero."
    Assert-True -Condition ($writingDoc -match 'qwen3\.5:9b' -and $writingDoc -match 'gemma3:12b' -and $writingDoc -match 'mistral-small3\.2' -and $writingDoc -match 'granite4:7b-a1b-h' -and $writingDoc -match 'No candidate.*product default') -Message "Writing-model candidates must remain evidence-gated and unpromoted."
    Assert-True -Condition ($blindEvidence -match "No comparative writing-quality promotion is justified" -and $blindEvidence -match "raw model output" -and $blindEvidence -match "intentionally excluded") -Message "Blind review evidence must remain sanitized and non-promotional."
    $blindTest = @(& $python.Source (Join-Path $repoRoot "scripts/test-blind-writing-review.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Blind writing review offline safety tests should pass."
    Assert-True -Condition (($blindTest -join "`n") -match "passed 12 offline safety checks") -Message "Blind writing review coverage should remain complete."
    $imageLifecycleOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-local-image-lifecycle-foundation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Local-image lifecycle simulation tests should pass."
    Assert-True -Condition (($imageLifecycleOutput -join "`n") -match "28 cases") -Message "Local-image lifecycle planning must cover install, update, rollback, recovery, retention, and uninstall without effects."
    $imageLicenseOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-audit-local-image-runtime.py"))
    Assert-Equal -Actual $imageLicenseOutput.ExitCode -Expected 0 -Message "Local-image runtime license audit security tests should pass. Output: $($imageLicenseOutput.Output)"
    Assert-True -Condition ($imageLicenseOutput.Output -match "25 fail-closed checks") -Message "Local-image runtime inventory must remain bounded, long-path-safe, narrowly Windows-RECORD-compatible, extraction-root-safe, link-safe, collision-safe, path-free, non-overwriting, and unable to grant redistribution authority."
    $imageEvidenceOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-build-local-image-runtime-review-evidence.py"))
    Assert-Equal -Actual $imageEvidenceOutput.ExitCode -Expected 0 -Message "Local-image candidate evidence hostile tests should pass. Output: $($imageEvidenceOutput.Output)"
    Assert-True -Condition ($imageEvidenceOutput.Output -match "9 hostile checks") -Message "Image-runtime inventory, notices, checksums, and SBOM evidence must remain deterministic, mutually consistent, path-safe, non-overwriting, and explicitly unfit for distribution."
    $roadmapLedgerOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-roadmap-closure-ledger.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Roadmap closure ledger tests should pass."
    Assert-True -Condition (($roadmapLedgerOutput -join "`n") -match "45 exact open-item classifications") -Message "Every open roadmap item must have exactly one dependency classification."
    $localBatchLedgerOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-local-batch-task-ledger.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Recovered local-batch task ledger tests should pass."
    Assert-True -Condition (($localBatchLedgerOutput -join "`n") -match "374 exact tasks across 18 phases") -Message "The recovered conversation plan must retain all 374 stable task records."
    $historyDevelopmentOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-development.py"))
    Assert-Equal -Actual $historyDevelopmentOutput.ExitCode -Expected 0 -Message "Conversation-history development database security tests should pass. Output: $($historyDevelopmentOutput.Output)"
    Assert-True -Condition ($historyDevelopmentOutput.Output -match "7 security checks") -Message "The development database must remain synthetic, temporary, residue-free, and outside runtime authority."
    $folderSelectionOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-folder-selection-foundation.py"))
    Assert-Equal -Actual $folderSelectionOutput.ExitCode -Expected 0 -Message "Folder-selection foundation security tests should pass. Output: $($folderSelectionOutput.Output)"
    Assert-True -Condition ($folderSelectionOutput.Output -match "16 security checks") -Message "Folder inspection must remain explicit, bounded, content-free, link-safe, type-safe, and unadmitted."
    $webQueryAdapterOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-web-research-query-adapter.py"))
    Assert-Equal -Actual $webQueryAdapterOutput.ExitCode -Expected 0 -Message "Web-research query-adapter security tests should pass. Output: $($webQueryAdapterOutput.Output)"
    Assert-True -Condition ($webQueryAdapterOutput.Output -match "17 security checks") -Message "The query adapter must remain fixed-provider, bounded, stable across provider ranking changes, and unable to accept model links."
    $webNativeTransportOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-web-research-native-transport.py"))
    Assert-Equal -Actual $webNativeTransportOutput.ExitCode -Expected 0 -Message "Native web-research transport security tests should pass. Output: $($webNativeTransportOutput.Output)"
    Assert-True -Condition ($webNativeTransportOutput.Output -match "23 offline security checks") -Message "The fixed-provider query transport must remain fixed-host, TLS-validated, DNS-revalidated, public-address-pinned, uncompressed, bounded, package-admitted, and unavailable to models or automatic follow-up."
    $webNativePageOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-web-research-native-page-transport.py"))
    Assert-Equal -Actual $webNativePageOutput.ExitCode -Expected 0 -Message "Native selected-page transport security tests should pass. Output: $($webNativePageOutput.Output)"
    Assert-True -Condition ($webNativePageOutput.Output -match "41 offline security checks") -Message "The fixed-provider selected-page transport must remain citation-bound, fixed-host, DNS-revalidated, pinned, bounded, inert, package-admitted, and unable to grant model-tool, active-navigation, file, page-execution, or follow-up authority."
    $webRuntimeOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-web-research-runtime.py"))
    Assert-Equal -Actual $webRuntimeOutput.ExitCode -Expected 0 -Message "Product web-research runtime hostile tests should pass. Output: $($webRuntimeOutput.Output)"
    Assert-True -Condition ($webRuntimeOutput.Output -match "48 hostile offline checks") -Message "The product research runtime must keep exact review, single-use approval, fixed-provider validation, inert content, memory cleanup, and protected local API gates fail closed."
    $webTransportGuardOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-offline-research-transport-guard.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Offline research transport-guard tests should pass."
    Assert-True -Condition (($webTransportGuardOutput -join "`n") -match "25 hostile and exclusion checks") -Message "Future transport receipts must enforce destination, DNS, rebinding, redirect, content, time, and size boundaries without network authority."
    $webApprovalOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-offline-research-approval-state.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Offline research approval-state tests should pass."
    Assert-True -Condition (($webApprovalOutput -join "`n") -match "17 exact-lifecycle checks") -Message "Research query and page approvals must be exact, single-use, memory-only, and cleared on lifecycle boundaries."
    $packageDependencyOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-package-dependency-admission.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Package dependency admission tests should pass."
    Assert-True -Condition (($packageDependencyOutput -join "`n") -match "12 exact-lock and non-admission checks") -Message "Package locks, builder inventory, workflow Python, and unadmitted ecosystems must remain aligned."
    $nonContinueProfileOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-non-continue-validation-profiles.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Non-Continue candidate profile tests should pass."
    Assert-True -Condition (($nonContinueProfileOutput -join "`n") -match "15 candidate-only safety checks") -Message "Candidate profiles must remain read-only, non-executable, private-safe, and unpromoted."
    $candidateSurfacePlanOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-agent-surface-candidate-plan.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Candidate agent-surface lifecycle tests should pass."
    Assert-True -Condition (($candidateSurfacePlanOutput -join "`n") -match "20 dry-run and injection checks") -Message "Candidate surface plans must use exact versions, safe local endpoints and config names, explicit rollback, and no effects or promotion."
    $publicCandidateOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-public-repository-candidate.py"))
    Assert-Equal -Actual $publicCandidateOutput.ExitCode -Expected 0 -Message "Public-repository candidate safety tests should pass. Output: $($publicCandidateOutput.Output)"
    Assert-True -Condition ($publicCandidateOutput.Output -match "8 fail-closed checks") -Message "Public candidates must remain immutable, permissive, object-only, unexecuted, and non-promotional."
    $publicStructureOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-public-repository-structure-validation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Public repository structure validation tests should pass."
    Assert-True -Condition (($publicStructureOutput -join "`n") -match "19 read-only boundary checks") -Message "Public repository structure selection must remain content-free, read-only, non-executing, and non-promotional."
    $futureExpansionOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-future-expansion-contracts.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Future expansion security contracts should pass."
    Assert-True -Condition (($futureExpansionOutput -join "`n") -match "26 fail-closed checks") -Message "Retrieval, research, audio, and video expansions must remain independently gated and non-authorizing."
    $postQuantumOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-post-quantum-readiness.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Post-quantum readiness hostile tests should pass."
    Assert-True -Condition (($postQuantumOutput -join "`n") -match "37 cases") -Message "PQC planning must remain inactive, hybrid-preferred, classical-fallback-compatible, downgrade-visible, key-free, and non-authorizing."
    $parserOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-parser-worker-foundation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Restricted parser-worker hostile tests should pass."
    Assert-True -Condition (($parserOutput -join "`n") -match "27 cases") -Message "The parser-worker foundation must reject hostile PDF, Office Open XML, and OpenDocument containers and grant no parser authority."
    $complexContainerOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-complex-document-container-review.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Office/OpenDocument synthetic container review should pass."
    Assert-True -Condition (($complexContainerOutput -join "`n") -match "49 deterministic security checks across 24 fixtures") -Message "Complex-document review must reject hostile ZIP/XML structures, empty, disguised, or encoded references, and traversal while remaining excluded from runtime and packages."
    $complexSemanticOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-complex-document-semantic-review.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Office/OpenDocument semantic review should pass."
    Assert-True -Condition (($complexSemanticOutput -join "`n") -match "62 checks across 19 fixtures") -Message "Complex-document semantic review must cover bounded richer provenance while rejecting formulas, tracked changes, charts, drawings, and over-budget content and remaining excluded from runtime and packages."
    $complexNativeOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-complex-document-native-foundation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Office/OpenDocument native review foundation should pass."
    Assert-True -Condition (($complexNativeOutput -join "`n") -match "12 offline checks") -Message "Complex-document native evidence must remain sanitized, source-only, and unadmitted."
    $complexParityOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-complex-document-source-package-parity.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Office/OpenDocument source/package parity exclusions should pass."
    Assert-True -Condition (($complexParityOutput -join "`n") -match "33 exclusion checks") -Message "Complex-document source evidence must not imply package, runtime, UI, provider, or user-document admission."
    $pdfCandidateOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-parser-candidate-review.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF parser candidate review tests should pass."
    Assert-True -Condition (($pdfCandidateOutput -join "`n") -match "39 fail-closed checks") -Message "The reviewed PDF candidate must remain uninstalled, unimported, and unadmitted."
    $pdfArtifactOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-parser-artifact-lock.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF parser artifact-lock tests should pass."
    Assert-True -Condition (($pdfArtifactOutput -join "`n") -match "33 fail-closed checks") -Message "The exact PDF candidate artifact must remain verified but uninstalled and unadmitted."
    $pdfArtifactHostileOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-parser-artifact-hostile.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF parser artifact hostile tests should pass."
    Assert-True -Condition (($pdfArtifactHostileOutput -join "`n") -match "10 cases") -Message "The artifact verifier must reject hostile wheel names, native binaries, expansion, entry counts, renames, and digest tampering."
    $pdfFixtureOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-parser-review-fixtures.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF parser review fixture tests should pass."
    Assert-True -Condition (($pdfFixtureOutput -join "`n") -match "78 checks and created 14 inert files") -Message "The deterministic PDF corpus must cover the required hostile categories without importing a parser or granting runtime authority."
    $pdfWorkerContractOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-worker-prototype-contract.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Restricted PDF worker prototype contract tests should pass."
    Assert-True -Condition (($pdfWorkerContractOutput -join "`n") -match "64 fail-closed checks") -Message "The review-only PDF worker must retain exact artifact identity, bounded transport, platform containment requirements, and zero runtime or package authority."
    $pdfWorkerBoundaryOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-worker-review-boundary.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF worker contract parity and package-exclusion tests should pass."
    Assert-True -Condition (($pdfWorkerBoundaryOutput -join "`n") -match "40 contract-parity and exclusion checks") -Message "The review-only worker must remain aligned to its limits and excluded from runtime dependencies and packages."
    $pdfNativeFoundationOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-native-validation-foundation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF native validation planning tests should pass."
    Assert-True -Condition (($pdfNativeFoundationOutput -join "`n") -match "33 offline security and parity checks") -Message "Native PDF planning must preserve bounded execution, sanitized evidence, false package parity, and unrun Linux/macOS states."
    $pdfIsolationOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-production-isolation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF production-isolation assessment tests should pass."
    Assert-True -Condition (($pdfIsolationOutput -join "`n") -match "27 fail-closed checks") -Message "PDF production isolation gaps must remain explicit and block admission."
    $pdfOsIsolationOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-os-isolation-gate.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF operating-system isolation evidence-gate tests should pass."
    Assert-True -Condition (($pdfOsIsolationOutput -join "`n") -match "37 checks") -Message "PDF OS isolation must require native exact-platform controls, reject WSL2 as native evidence, and grant no runtime authority."
    $pdfIntakeOutput = @(& $python.Source (Join-Path $repoRoot "scripts/verify-pdf-corpus-intake.py") --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF corpus intake hostile tests should pass."
    Assert-True -Condition (($pdfIntakeOutput -join "`n") -match "23 offline cases") -Message "PDF corpus intake must reject unsafe provenance, destination, licensing, privacy, integrity, and retention records without network access."
    $pdfResearchOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-corpus-research-foundation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF corpus metadata research tests should pass."
    Assert-True -Condition (($pdfResearchOutput -join "`n") -match "19 non-acquisition checks") -Message "PDF corpus research must select and download no external artifact."
    $pdfParityOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-pdf-source-package-parity-foundation.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "PDF source/package parity foundation should pass."
    Assert-True -Condition (($pdfParityOutput -join "`n") -match "15 exclusion checks") -Message "PDF package parity must remain false while all candidate components are excluded."
    $statusConsistencyOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-project-status-consistency.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Project status consistency hostile tests should pass."
    Assert-True -Condition (($statusConsistencyOutput -join "`n") -match "Project status consistency hostile tests passed") -Message "The complete roadmap, README, architecture, TODO, and project status must fail closed on drift without duplicating a mutable test count."
    $researchBoundaryOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-offline-web-research-boundary.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Offline web-research boundary hostile tests should pass."
    Assert-True -Condition (($researchBoundaryOutput -join "`n") -match "28 checks") -Message "Research query/result/citation validation must remain fixed-provider, inert, network-free, and runtime-unadmitted."
    $researchPageOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-offline-research-page-text.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Offline research page-text hostile tests should pass."
    Assert-True -Condition (($researchPageOutput -join "`n") -match "27 checks") -Message "Research page text must remain structurally bounded, inert, network-free by itself, and packaged only through the fixed selected-page transport."
    $researchSynthesisOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-offline-research-cited-synthesis.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Offline cited-synthesis hostile tests should pass."
    Assert-True -Condition (($researchSynthesisOutput -join "`n") -match "26 checks") -Message "Research synthesis must remain source-bound, exactly cited, link-free, effect-free, and runtime-unadmitted."
    $trustedCitationOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-web-research-trusted-citation-renderer.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Trusted citation renderer foundation tests should pass."
    Assert-True -Condition (($trustedCitationOutput -join "`n") -match "40 checks") -Message "Trusted citations must remain exact, text-only, destination-disclosed, accessible, memory-only, runtime-admitted only from the fixed provider, and unable to gain navigation, model-tool, or persistence authority."
    $researchReviewOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-web-research-approval-review.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Research approval review foundation tests should pass."
    Assert-True -Condition (($researchReviewOutput -join "`n") -match "64 checks") -Message "Research review must remain explicit, accessible, single-use, memory-only, and able to start only the exact approved fixed-provider request while denying model-tool, navigation, download, follow-up, and persistence authority."
    Assert-True -Condition ($wikiMap -match "docs/local-web-mvp\.md" -and $wikiMap -match "docs/writing-model-evaluation\.md" -and $wikiMap -match "examples/blind-writing-quality-review\.md" -and $wikiMap -match "docs/local-image-runtime-license-review\.md" -and $wikiMap -match "docs/restricted-parser-worker-foundation\.md" -and $wikiMap -match "docs/pdf-production-isolation\.md" -and $wikiMap -match "examples/restricted-pdf-worker-validation\.md" -and $wikiMap -match "examples/complex-document-container-validation\.md" -and $wikiMap -match "examples/complex-document-semantic-validation\.md" -and $wikiMap -match "examples/restricted-pdf-native-validation\.md" -and $wikiMap -match "docs/project-status-consistency\.md" -and $wikiMap -match "docs/controlled-web-research-foundation\.md") -Message "Local-web, writing-model, image-runtime license, restricted-parser, status-consistency, and controlled-research guidance and evidence should be mapped to the wiki."
}

Invoke-PackTest "task composition and repository privacy foundations fail closed" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for composition and privacy validation."
    $compositionOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-task-composition.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Task composition hostile tests should pass."
    Assert-True -Condition (($compositionOutput -join "`n") -match "19 bounded, effect-free checks") -Message "Task composition coverage should remain complete."
    $admissionOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-task-execution-admission.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Task execution-admission hostile tests should pass."
    Assert-True -Condition (($admissionOutput -join "`n") -match "49 cases") -Message "Execution admission should cover effect scope, typed intermediates, approvals, retries, cancellation, and recovery."
    $journalOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-task-effect-journal.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Task effect-journal hostile tests should pass."
    Assert-True -Condition (($journalOutput -join "`n") -match "46 cases") -Message "Effect journal should cover digest binding, bounded time, ordering, completion claims, cancellation, retry, and recovery without effects."
    $milestone22Output = @(& $python.Source (Join-Path $repoRoot "scripts/test-milestone22-admission-readiness.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Milestone 22 admission-readiness hostile tests should pass."
    Assert-True -Condition (($milestone22Output -join "`n") -match "20 cases") -Message "Milestone 22 admission readiness should keep deferred and blocked gates explicit without granting authority."
    $signingOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-code-signing-readiness.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Code-signing readiness checks should pass."
    Assert-True -Condition (($signingOutput -join "`n") -match "23 effect-free checks") -Message "Code-signing readiness must remain manual, narrowly scoped, unpublished, and fail closed."
    $artifactSigningOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-windows-artifact-signing-workflow.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Windows Artifact Signing workflow checks should pass."
    Assert-True -Condition (($artifactSigningOutput -join "`n") -match "31 fail-closed checks") -Message "Windows signing must remain manual, exact-source, digest-bound, OIDC-only, launcher-only, and unable to publish a release."
    $runtimeComponentOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-portable-runtime-components.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Portable runtime component hostile tests should pass."
    Assert-True -Condition (($runtimeComponentOutput -join "`n") -match "20 cases") -Message "Runtime component evidence must reject unclassified, unsafe, duplicate, and malformed files and enforce the selected application version."
    $buildProvenanceOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-portable-build-provenance.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Portable build provenance hostile tests should pass."
    Assert-True -Condition (($buildProvenanceOutput -join "`n") -match "33 cases") -Message "Hosted Python distribution provenance, current protected-resource integrity, modified-source snapshot identity, protected-resource trust updates, repository-local build-tool selection, build caches, and output confinement must remain explicit and fail closed."
    $macAppOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-build-macos-development-app.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "macOS development app builder tests should pass."
    Assert-True -Condition (($macAppOutput -join "`n") -match "3 passed") -Message "The macOS app wrapper must preserve its bounded layout, embedded runtime, inventory, and development-only trust state."
    $macAppValidatorOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-validate-macos-development-app.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "macOS development app validator tests should pass."
    Assert-True -Condition (($macAppValidatorOutput -join "`n") -match "4 passed") -Message "The macOS app verifier must reject tampering, unexpected output, and unsafe archive members."
    $macAppSummaryOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-summarize-alpha2-macos-development-app.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "macOS development app summary tests should pass."
    Assert-True -Condition (($macAppSummaryOutput -join "`n") -match "4 passed") -Message "Physical macOS app evidence must bind native architecture, package tests, and an exact packaged-browser receipt without retaining private tool output or granting release authority."
    $privacyOutput = @(& $python.Source (Join-Path $repoRoot "scripts/verify-public-repository-privacy.py") --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Public repository privacy scanner self-test should pass."
    $privacyScan = @(& $python.Source (Join-Path $repoRoot "scripts/verify-public-repository-privacy.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Reachable history and the complete non-ignored working tree must pass the public-repository privacy scan. Output: $($privacyScan -join ' ')"
    Assert-True -Condition (($privacyScan -join "`n") -match "tracked or untracked non-ignored working files") -Message "Privacy validation must cover pending files before they can be committed."
    $contract = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/task-composition-contract.json") | ConvertFrom-Json
    Assert-True -Condition ($contract.mode -eq "simulation-only" -and -not $contract.executionAllowed -and -not $contract.security.processCreationAllowed -and -not $contract.security.filesystemAccessAllowed -and -not $contract.security.networkAccessAllowed -and -not $contract.security.machineModificationAllowed) -Message "Composition must remain effect-free and plan-only."
    $admission = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/task-execution-admission-contract.json") | ConvertFrom-Json
    Assert-True -Condition (-not $admission.runtimeAdmitted -and -not $admission.approvalReceipt.opaqueSecretAcceptedBySimulation -and -not $admission.approvalReceipt.rendererMayIssue -and -not $admission.result.approvalAcceptedForExecution -and -not $admission.result.executionAllowed) -Message "Execution-admission simulation must issue no token and grant no execution authority."
    $journal = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/task-effect-journal-contract.json") | ConvertFrom-Json
    Assert-True -Condition (-not $journal.runtimeAdmitted -and -not $journal.record.scenarioClaimsAreAuthoritativeEvidence -and -not $journal.result.journalPersisted -and -not $journal.result.effectCompletionProven -and -not $journal.result.executionAllowed) -Message "Effect-journal simulation must persist nothing, prove no effect, and grant no execution authority."
}

Invoke-PackTest "conversation history foundation is typed bounded and effect free" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for conversation-history foundation validation."
    $output = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-foundation.py"))
    Assert-Equal -Actual $output.ExitCode -Expected 0 -Message "Conversation-history hostile tests should pass. Output: $($output.Output)"
    Assert-True -Condition ($output.Output -match "45 bounded, effect-free checks") -Message "Conversation-history foundation coverage should remain complete."
    foreach ($historyTest in @("scripts/test-conversation-history-development.py", "scripts/test-conversation-history-store.py")) {
        $historyOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot $historyTest))
        Assert-Equal -Actual $historyOutput.ExitCode -Expected 0 -Message "Conversation-history development test should pass: $historyTest. Output: $($historyOutput.Output)"
    }
    $windowsKeyOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-windows-key-protection.py"))
    Assert-Equal -Actual $windowsKeyOutput.ExitCode -Expected 0 -Message "Windows current-user DPAPI synthetic-key checks should pass. Output: $($windowsKeyOutput.Output)"
    Assert-True -Condition ($windowsKeyOutput.Output -match "16 security checks") -Message "Windows key protection must cover current-user scope, fail-closed behavior, tamper refusal, mutable plaintext handling, and package exclusion."
    $windowsPersistenceOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-windows-wrapped-key-persistence.py"))
    Assert-Equal -Actual $windowsPersistenceOutput.ExitCode -Expected 0 -Message "Windows wrapped-key temporary persistence checks should pass. Output: $($windowsPersistenceOutput.Output)"
    Assert-True -Condition ($windowsPersistenceOutput.Output -match "23 security checks") -Message "Windows temporary persistence must cover exclusive creation, no-replace racing, recovery, fail-closed tamper/missing-key behavior, cleanup, deferred ACL admission, and package exclusion."
    $windowsAclOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-windows-per-user-acl.py"))
    Assert-Equal -Actual $windowsAclOutput.ExitCode -Expected 0 -Message "Windows per-user ACL primitive checks should pass. Output: $($windowsAclOutput.Output)"
    Assert-True -Condition ($windowsAclOutput.Output -match "24 checks") -Message "Windows ACL proof must cover protected inheritance, exact user/System principals, widened-rule refusal, cleanup, and package exclusion."
    $encryptionReviewOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-encryption-dependency-review.py"))
    Assert-Equal -Actual $encryptionReviewOutput.ExitCode -Expected 0 -Message "Conversation-history encryption dependency review should fail closed. Output: $($encryptionReviewOutput.Output)"
    Assert-True -Condition ($encryptionReviewOutput.Output -match "20 fail-closed checks") -Message "Encryption dependency review must preserve exact version, provenance, license, binding, package, and authority gates."
    $linuxSecretOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-linux-secret-service-availability.py"))
    Assert-Equal -Actual $linuxSecretOutput.ExitCode -Expected 0 -Message "Linux Secret Service availability boundary checks should pass. Output: $($linuxSecretOutput.Output)"
    Assert-True -Condition ($linuxSecretOutput.Output -match "27 offline checks") -Message "Linux Secret Service boundary must remain system-path pinned, non-activating, sanitized, bounded, and package-excluded."
    $macosKeychainOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-macos-keychain-availability.py"))
    Assert-Equal -Actual $macosKeychainOutput.ExitCode -Expected 0 -Message "macOS Keychain availability boundary checks should pass. Output: $($macosKeychainOutput.Output)"
    Assert-True -Condition ($macosKeychainOutput.Output -match "30 offline checks") -Message "macOS Keychain boundary must remain system-path pinned, operation-free, sanitized, bounded, and package-excluded."
    $historyReadinessOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot "scripts/test-conversation-history-activation-readiness.py"))
    Assert-Equal -Actual $historyReadinessOutput.ExitCode -Expected 0 -Message "Conversation-history activation readiness checks should pass. Output: $($historyReadinessOutput.Output)"
    Assert-True -Condition ($historyReadinessOutput.Output -match "31 fail-closed checks") -Message "Saved-history readiness must keep every admission gate explicit and Private session effective."
    $contract = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-contract.json") | ConvertFrom-Json
    $schema = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-schema.json") | ConvertFrom-Json
    $policy = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/local-web-runtime-policy.json") | ConvertFrom-Json
    Assert-True -Condition ($contract.status -eq "simulation-only-not-runtime-admitted" -and $contract.defaultMode -eq "private-session") -Message "Conversation history must remain simulation-only and Private session by default."
    foreach ($property in $contract.activation.PSObject.Properties) {
        Assert-True -Condition (-not [bool]$property.Value) -Message "Conversation-history activation effect should remain false: $($property.Name)"
    }
    foreach ($property in $contract.effects.PSObject.Properties) {
        Assert-True -Condition (-not [bool]$property.Value) -Message "Conversation-history runtime effect should remain false: $($property.Name)"
    }
    Assert-True -Condition (-not $contract.storage.runtimeDependencyAdmitted -and -not $contract.storage.encryptionAtRestAdmitted -and $contract.lifecycle.privateSessionWriteFree) -Message "Storage and encryption must remain unadmitted while Private session stays write-free."
    Assert-True -Condition ($contract.storage.architectureReviewCompleted -and -not $contract.storage.databaseKeyStoredBesideDatabaseAllowed -and -not $contract.storage.plaintextKeyFallbackAllowed -and $contract.storage.credentialStoreUnavailableBehavior -eq "fail-closed-private-session") -Message "Reviewed key management must fail closed without plaintext or beside-database key fallback."
    Assert-True -Condition (-not $contract.keyManagement.runtimeAdmitted -and -not $contract.keyManagement.databaseKeyGenerationAllowed -and -not $contract.keyManagement.databaseKeyWrapAllowed -and -not $contract.keyManagement.automaticDatabaseResetOnKeyLossAllowed -and $contract.keyManagement.platformCandidates.windows -eq "dpapi-current-user" -and $contract.keyManagement.platformCandidates.linux -eq "secret-service-user-session" -and $contract.keyManagement.platformCandidates.macos -eq "keychain-services-current-user") -Message "Cross-platform key candidates must stay inactive, user-scoped, and fail closed on key loss."
    Assert-True -Condition ($schema.status -eq "simulation-only-no-executable-ddl" -and -not $schema.executableSqlIncluded) -Message "The logical schema must contain no executable SQL."
    $foundation = $policy.inactiveFoundations.conversationHistory
    Assert-True -Condition (-not $foundation.runtimeRouteAllowed -and -not $foundation.databaseOpenAllowed -and -not $foundation.databaseCreateAllowed -and -not $foundation.filesystemWriteAllowed -and -not $foundation.browserStorageAllowed) -Message "The local web policy must expose no conversation-history storage authority."
    $planner = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "scripts/simulate-conversation-history.py")
    Assert-True -Condition ($planner -notmatch "import sqlite3|sqlite3\.connect") -Message "The simulation-only planner must not import or connect to SQLite."
    $windowsKeyContract = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-windows-key-protection.json") | ConvertFrom-Json
    Assert-True -Condition ($windowsKeyContract.status -eq "development-synthetic-key-only" -and $windowsKeyContract.mechanism.provider -eq "windows-dpapi-current-user" -and -not $windowsKeyContract.mechanism.cryptProtectLocalMachineAllowed -and -not $windowsKeyContract.mechanism.plaintextFallbackAllowed) -Message "Windows key protection must stay current-user scoped with no machine scope or plaintext fallback."
    foreach ($property in $windowsKeyContract.authority.PSObject.Properties) {
        if ($property.Name -ne "syntheticDevelopmentValidationAllowed") {
            Assert-True -Condition (-not [bool]$property.Value) -Message "Windows key-protection authority must remain inactive: $($property.Name)"
        }
    }
    $windowsPersistenceContract = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-windows-wrapped-key-persistence.json") | ConvertFrom-Json
    Assert-True -Condition ($windowsPersistenceContract.status -eq "development-synthetic-temporary-only" -and $windowsPersistenceContract.storage.testOwnedTemporaryDirectoryOnly -and -not $windowsPersistenceContract.storage.callerPathAllowed -and $windowsPersistenceContract.storage.atomicNoReplaceRenameRequired -and $windowsPersistenceContract.storage.productionAclAdmissionRequired -and -not $windowsPersistenceContract.storage.productionAclAdmissionProven) -Message "Windows wrapped-key persistence must remain temporary, path-free, no-replace, and explicit that production ACL admission is unproved."
    Assert-True -Condition (-not $windowsPersistenceContract.recovery.automaticResetAllowed -and -not $windowsPersistenceContract.recovery.plaintextFallbackAllowed) -Message "Wrapped-key recovery must neither reset nor fall back to plaintext."
    foreach ($property in $windowsPersistenceContract.authority.PSObject.Properties) {
        if ($property.Name -ne "syntheticTemporaryValidationAllowed") {
            Assert-True -Condition (-not [bool]$property.Value) -Message "Windows wrapped-key persistence authority must remain inactive: $($property.Name)"
        }
    }
    $windowsAclContract = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-windows-per-user-acl.json") | ConvertFrom-Json
    Assert-True -Condition ($windowsAclContract.status -eq "development-synthetic-temporary-only" -and $windowsAclContract.acl.testOwnedTemporaryDirectoryOnly -and -not $windowsAclContract.acl.callerPathAllowed -and $windowsAclContract.acl.inheritanceMustBeProtected -and $windowsAclContract.acl.unexpectedPrincipalFailsClosed -and -not $windowsAclContract.acl.productionApplicationDirectoryProven) -Message "Windows ACL proof must remain path-free, synthetic, protected, fail closed, and explicit that the application directory is unproved."
    foreach ($property in $windowsAclContract.authority.PSObject.Properties) {
        if ($property.Name -ne "syntheticTemporaryValidationAllowed") {
            Assert-True -Condition (-not [bool]$property.Value) -Message "Windows ACL proof authority must remain inactive: $($property.Name)"
        }
    }
    $linuxSecretContract = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-linux-secret-service-availability.json") | ConvertFrom-Json
    Assert-True -Condition ($linuxSecretContract.status -eq "development-availability-probe-only" -and -not $linuxSecretContract.probe.serviceActivationAllowed -and -not $linuxSecretContract.probe.methodCallAllowed -and -not $linuxSecretContract.probe.secretReadAllowed -and -not $linuxSecretContract.probe.secretWriteAllowed -and -not $linuxSecretContract.probe.rawOutputReturned) -Message "Linux Secret Service probing must remain non-activating, method-free, secret-free, and sanitized."
    foreach ($property in $linuxSecretContract.authority.PSObject.Properties) {
        if ($property.Name -ne "availabilityProbeAllowed") {
            Assert-True -Condition (-not [bool]$property.Value) -Message "Linux Secret Service authority must remain inactive: $($property.Name)"
        }
    }
    $macosKeychainContract = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-macos-keychain-availability.json") | ConvertFrom-Json
    Assert-True -Condition ($macosKeychainContract.status -eq "development-availability-probe-only" -and -not $macosKeychainContract.probe.keychainListAllowed -and -not $macosKeychainContract.probe.keychainOpenAllowed -and -not $macosKeychainContract.probe.itemReadAllowed -and -not $macosKeychainContract.probe.itemWriteAllowed -and -not $macosKeychainContract.probe.rawOutputReturned) -Message "macOS Keychain probing must remain operation-free and sanitized."
    foreach ($property in $macosKeychainContract.authority.PSObject.Properties) {
        if ($property.Name -ne "availabilityProbeAllowed") {
            Assert-True -Condition (-not [bool]$property.Value) -Message "macOS Keychain authority must remain inactive: $($property.Name)"
        }
    }
    $historyReadiness = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/conversation-history-activation-readiness.json") | ConvertFrom-Json
    Assert-True -Condition ($historyReadiness.status -eq "blocked-private-session-only" -and $historyReadiness.defaultMode -eq "private-session" -and -not $historyReadiness.activationAllowed) -Message "Saved history must remain blocked and Private session must remain effective."
    Assert-Equal -Actual @($historyReadiness.requiredGates).Count -Expected 8 -Message "Saved-history admission must retain all eight reviewed gates."
    Assert-True -Condition (-not (@($historyReadiness.requiredGates) | Where-Object status -ne "open")) -Message "Every saved-history admission gate must remain visibly open until matching evidence exists."
    foreach ($property in $historyReadiness.effects.PSObject.Properties) {
        Assert-True -Condition (-not [bool]$property.Value) -Message "Saved-history readiness evaluation must remain effect free: $($property.Name)"
    }
}

Invoke-PackTest "system readiness and setup planning remain effect free" {
    $python = Get-Command python -ErrorAction SilentlyContinue
    if (-not $python) { $python = Get-Command python3 -ErrorAction SilentlyContinue }
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for readiness validation."
    $paths = @(
        "scripts/system_readiness.py",
        "scripts/test-system-readiness.py",
        "scripts/macos_installed_ollama.py",
        "scripts/test-macos-installed-ollama.py",
        "scripts/alpha_platform.py",
        "scripts/test-alpha-platform.py",
        "scripts/linux_alpha.py",
        "scripts/test-linux-alpha.py",
        "scripts/alpha2-linux-native-profile-gates.py",
        "scripts/test-alpha2-linux-native-profile-gates.py",
        "scripts/test-linux-alpha-runtime.py",
        "scripts/test-linux-alpha-setup.py",
        "scripts/test-linux-runtime-supply-chain.py",
        "scripts/audit-linux-runtime-supply-chain.py",
        "config/linux-alpha-contract.json",
        "config/linux-alpha-component-registry.json",
        "config/linux-runtime-artifact-review.json",
        "config/linux-model-artifact-review.json",
        "examples/fixtures/alpha-platform-adapter-cases.json",
        "examples/fixtures/linux-system-detection-cases.json",
        "scripts/simulate-install-broker.py",
        "config/system-readiness-contract.json",
        "config/setup-plan-contract.json",
        "config/install-component-registry.json",
        "config/install-artifact-registry.json",
        "config/installation-broker-contract.json",
        "config/offline-installer-lifecycle-contract.json",
        "scripts/simulate-offline-installer-lifecycle.py",
        "scripts/test-offline-installer-lifecycle.py",
        "examples/fixtures/offline-installer-lifecycle-request.json",
        "docs/offline-installer-lifecycle-foundation.md",
        "examples/fixtures/installation-simulation-request.json"
    )
    foreach ($path in $paths) {
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $path) -PathType Leaf) -Message "Readiness foundation file should exist: $path"
    }
    $output = @(& $python.Source (Join-Path $repoRoot "scripts/test-system-readiness.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Readiness security tests should pass. Output: $($output -join ' ')"
    $readinessCoverage = [regex]::Match(($output -join "`n"), "passed: (?<count>\d+)")
    Assert-True -Condition ($readinessCoverage.Success -and [int]$readinessCoverage.Groups["count"].Value -ge 85) -Message "Readiness test coverage should remain complete."
    $macOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-macos-installed-ollama.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "macOS installed-Ollama lifecycle tests should pass. Output: $($macOutput -join ' ')"
    $macCoverage = [regex]::Match(($macOutput -join "`n"), "passed: (?<count>\d+)")
    Assert-True -Condition ($macCoverage.Success -and [int]$macCoverage.Groups["count"].Value -ge 29) -Message "macOS installed-Ollama test coverage should remain complete."
    foreach ($alphaTest in @(
        "scripts/test-windows-alpha.py",
        "scripts/test-windows-alpha-setup.py",
        "scripts/test-windows-alpha-job-lifecycle.py",
        "scripts/test-diagnostic-logging.py",
        "scripts/test-education-policy.py",
        "scripts/test-education-evaluation.py",
        "scripts/test-windows-user-paths.py",
        "scripts/test-windows-alpha-web-policy.py",
        "scripts/test-alpha-platform.py",
        "scripts/test-linux-alpha.py",
        "scripts/test-alpha2-linux-native-profile-gates.py",
        "scripts/test-linux-alpha-runtime.py",
        "scripts/test-linux-alpha-setup.py",
        "scripts/test-linux-runtime-supply-chain.py",
        "scripts/test-alpha-release.py",
        "scripts/test-alpha2-release-contract.py",
        "scripts/test-alpha2-native-package-validation.py",
        "scripts/test-alpha2-promotion-readiness.py",
        "scripts/test-alpha2-hosted-candidate-result.py",
        "scripts/test-novice-experience.py",
        "scripts/test-windows-alpha-stage-ledger.py",
        "scripts/test-windows-alpha-candidate.py",
        "scripts/test-windows-alpha2-candidate.py",
        "scripts/test-linux-alpha2-candidate.py",
        "scripts/test-verify-alpha2-candidate-pair.py",
        "scripts/test-windows-alpha-release-record.py",
        "scripts/test-private-alpha-readiness.py"
    )) {
        $alphaOutput = @(& $python.Source (Join-Path $repoRoot $alphaTest) 2>&1)
        Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Alpha platform hostile test should pass: $alphaTest. Output: $($alphaOutput -join ' ')"
    }
    $readiness = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/system-readiness-contract.json") | ConvertFrom-Json
    $broker = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/installation-broker-contract.json") | ConvertFrom-Json
    Assert-True -Condition (-not $readiness.probePolicy.shellAllowed -and -not $readiness.probePolicy.networkAllowed -and -not $readiness.probePolicy.installationAllowed) -Message "Readiness probes must remain shell-free and effect-free."
    Assert-True -Condition (-not $broker.runtimeAdmitted -and $broker.implementationStatus -eq "simulation-only") -Message "Installation broker must remain simulation-only."
    $lifecycleOutput = @(& $python.Source (Join-Path $repoRoot "scripts/test-offline-installer-lifecycle.py") 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Offline installer lifecycle hostile tests should pass. Output: $($lifecycleOutput -join ' ')"
    Assert-True -Condition (($lifecycleOutput -join "`n") -match "38 checks") -Message "Offline installer lifecycle coverage should remain complete."
    $lifecycle = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/offline-installer-lifecycle-contract.json") | ConvertFrom-Json
    $artifacts = Get-Content -Raw -LiteralPath (Join-Path $repoRoot "config/install-artifact-registry.json") | ConvertFrom-Json
    Assert-True -Condition (-not $lifecycle.runtimeAdmitted -and $lifecycle.implementationStatus -eq "simulation-only" -and -not ($lifecycle.machineEffects.PSObject.Properties.Value -contains $true)) -Message "Installer lifecycle must remain simulation-only with every machine effect false."
    Assert-True -Condition (-not $artifacts.runtimeAdmitted -and $artifacts.defaultDecision -eq "deny" -and $artifacts.artifacts.Count -eq 0) -Message "No installer artifact may be admitted by the preparation registry."
}

if ($IsWindows) {
    Invoke-PackTest "local web setup wizard completes in a headless browser" {
        $node = Get-Command node -ErrorAction SilentlyContinue
        Assert-True -Condition ($null -ne $node) -Message "Node.js is required for the dependency-free Windows browser test."
        $browserTest = Join-Path $repoRoot "scripts/test-haven42-web-browser.mjs"
        Assert-True -Condition (Test-Path -LiteralPath $browserTest -PathType Leaf) -Message "Headless browser test should exist."
        $browserSource = Get-Content -LiteralPath $browserTest -Raw
        Assert-True -Condition ($browserSource -match "LOCAL_WEB_STARTUP_TIMEOUT_MS = 45000" -and $browserSource -match "local-web-exited-") -Message "The browser harness should tolerate cold native startup and report early server exits."
        $browserOutput = @(& $node.Source $browserTest 2>&1)
        Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "The local-web setup wizard should complete in a headless Chromium browser. Output: $($browserOutput -join ' ')"
        $browserCoverage = [regex]::Match(($browserOutput -join "`n"), "passed: (?<count>\d+) checks")
        Assert-True -Condition ($browserCoverage.Success -and [int]$browserCoverage.Groups["count"].Value -ge 333) -Message "The headless browser flow should exercise at least the admitted 333-check security baseline."
    }
}

Invoke-PackTest "media onboarding and quantization foundations fail closed" {
    $imageContractPath = Join-Path $repoRoot "config/local-image-onboarding-contract.json"
    $planContractPath = Join-Path $repoRoot "config/quantization-plan-contract.json"
    $artifactContractPath = Join-Path $repoRoot "config/quantized-artifact-manifest-contract.json"
    $matrixPath = Join-Path $repoRoot "config/quantization-support-matrix.json"
    $plannerPath = Join-Path $repoRoot "scripts/quantization-planner.py"
    $engineRegistryPath = Join-Path $repoRoot "config/inference-engine-registry.json"
    $engineDocPath = Join-Path $repoRoot "docs/inference-engine-architecture.md"
    $engineEvidencePath = Join-Path $repoRoot "examples/inference-engine-validation.md"
    $crossMatrixPath = Join-Path $repoRoot "examples/cross-accelerator-model-matrix.json"
    $crossRunnerPath = Join-Path $repoRoot "scripts/run-cross-accelerator-model-matrix.py"
    $crossRunnerTestsPath = Join-Path $repoRoot "scripts/test-cross-accelerator-model-matrix.py"
    $crossFollowOnPath = Join-Path $repoRoot "scripts/run-cross-accelerator-followons.py"
    $crossFollowOnTestsPath = Join-Path $repoRoot "scripts/test-cross-accelerator-followons.py"
    $plannerSource = Get-Content -LiteralPath $plannerPath -Raw
    Assert-True -Condition ($plannerSource -match 'plan_parser\.add_argument\("--output", required=True' -and $plannerSource -match "write_new_file\(output_path" -and $plannerSource -notmatch 'print\(json\.dumps\(create_plan') -Message "Quantization plans must use an exclusive output file and never log the plan."

    foreach ($path in @($imageContractPath, $planContractPath, $artifactContractPath, $matrixPath, $plannerPath, $engineRegistryPath, $engineDocPath, $engineEvidencePath, $crossMatrixPath, $crossRunnerPath, $crossRunnerTestsPath, $crossFollowOnPath, $crossFollowOnTestsPath)) {
        Assert-True -Condition (Test-Path -LiteralPath $path) -Message "Roadmap foundation file should exist: $path"
    }

    $image = Get-Content -LiteralPath $imageContractPath -Raw | ConvertFrom-Json
    Assert-True -Condition (-not $image.distributionBoundary.externalProviderSoftwareBundled -and -not $image.distributionBoundary.providerModelsBundled -and -not $image.distributionBoundary.acceleratorDriversOrRuntimesBundled -and -not $image.distributionBoundary.providerInstallersOrUpdaterPayloadsBundled) -Message "External provider engines, models, accelerator runtimes, and installers must remain outside Haven 42 packages."
    Assert-True -Condition ($image.distributionBoundary.existingProviderConnectionAllowed -and $image.distributionBoundary.separateUserManagedAcquisitionRequired -and $image.distributionBoundary.havenRuntimeDependenciesMayBeBundledOnlyWhenReviewed) -Message "Haven may connect to separately acquired providers while bundling only reviewed dependencies required by Haven itself."
    $plan = Get-Content -LiteralPath $planContractPath -Raw | ConvertFrom-Json
    $artifact = Get-Content -LiteralPath $artifactContractPath -Raw | ConvertFrom-Json
    $matrix = Get-Content -LiteralPath $matrixPath -Raw | ConvertFrom-Json
    $engines = Get-Content -LiteralPath $engineRegistryPath -Raw | ConvertFrom-Json
    $crossMatrix = Get-Content -LiteralPath $crossMatrixPath -Raw | ConvertFrom-Json
    Assert-Equal -Actual $image.schemaVersion -Expected 1 -Message "Image onboarding contract should be schema v1."
    Assert-True -Condition (-not $image.externalServerRequired -and $image.executionDefault -eq "dry-run") -Message "Consumer image onboarding should be local and dry-run first."
    Assert-True -Condition (-not $image.discovery.silentCpuFallbackAllowed) -Message "Image onboarding should reject silent CPU fallback."
    Assert-True -Condition (-not $image.selection.evidenceInheritanceAcrossProfilesAllowed) -Message "Image evidence should not cross profiles."
    Assert-True -Condition ($image.promotion.failedProfileLeavesDocumentationOnly) -Message "Failed image profiles should leave documentation only."
    Assert-True -Condition ($plan.selection.trustedExistingArtifactPreferred -and -not $plan.selection.silentCpuFallbackAllowed) -Message "Quantization planning should prefer trusted artifacts and reject silent fallback."
    Assert-True -Condition ($artifact.output.storageOutsideEngineAndRepository -and $artifact.activation.previousKnownGoodRetained) -Message "Quantized artifacts should stay outside the engine and preserve rollback."
    Assert-Equal -Actual $matrix.defaultDecision -Expected "no-safe-recommendation" -Message "Unknown quantization compatibility should fail closed."
    foreach ($format in @("gguf", "mlx", "awq", "gptq", "fp8", "int4")) {
        Assert-True -Condition (@($matrix.formats | Where-Object { $_.format -eq $format }).Count -eq 1) -Message "Quantization matrix should include $format."
    }
    Assert-Equal -Actual $engines.schemaVersion -Expected 1 -Message "Inference engine registry should be schema v1."
    Assert-Equal -Actual ($engines.layers -join ",") -Expected "capability,provider-contract,inference-engine,hardware-backend,model-artifact" -Message "Inference engine registry should preserve layer separation."
    Assert-True -Condition (-not $engines.selection.silentCpuFallbackAllowed -and -not $engines.selection.evidenceInheritanceAcrossEnginesBackendsOrHardwareAllowed) -Message "Engine selection should reject silent fallback and cross-profile evidence inheritance."
    Assert-Equal -Actual $crossMatrix.schemaVersion -Expected 1 -Message "Cross-accelerator matrix should be schema v1."
    Assert-Equal -Actual $crossMatrix.runtime.commit -Expected "67b9b0e7f6ce45d929a4411907d3c48ec719e81c" -Message "Cross-accelerator comparisons must remain pinned to the reviewed llama.cpp commit."
    Assert-Equal -Actual @($crossMatrix.models).Count -Expected 11 -Message "The portable cross-accelerator corpus should retain all eleven reviewed model artifacts."
    Assert-Equal -Actual @($crossMatrix.models | Select-Object -ExpandProperty id -Unique).Count -Expected 11 -Message "Cross-accelerator model ids must be unique."
    Assert-True -Condition (-not $crossMatrix.security.networkUseDuringInference -and -not $crossMatrix.security.listenersAllowed -and -not $crossMatrix.security.shellExecutionAllowed -and $crossMatrix.security.hashVerificationRequired -and $crossMatrix.security.fullGpuOffloadRequired) -Message "Cross-accelerator inference must stay offline, listener-free, shell-free, hash-pinned, and fully offloaded."
    $crossRunnerSource = Get-Content -LiteralPath $crossRunnerPath -Raw
    Assert-True -Condition ($crossRunnerSource -match "shell=False" -and $crossRunnerSource -match "--single-turn" -and $crossRunnerSource -notmatch "requests|urllib|http\.client|import socket") -Message "The lab runner must remain noninteractive, shell-free, and network-incapable."
    Assert-True -Condition ($crossRunnerSource -match "--wsl-dxg" -and $crossRunnerSource -match 'HSA_ENABLE_DXG_DETECTION.*=.*"1"' -and $crossRunnerSource -match "stat\.S_ISCHR" -and $crossRunnerSource -match "verified WSL kernel" -and $crossRunnerSource -match 'Path\("/dev/dxg"\)') -Message "WSL2 HIP must remain explicit, use a fixed DXG flag, verify WSL, and require the real character device."
    $crossFollowOnSource = Get-Content -LiteralPath $crossFollowOnPath -Raw
    Assert-True -Condition ($crossFollowOnSource -match "BASELINE\.run_process" -and $crossFollowOnSource -notmatch "import subprocess|requests|urllib|http\.client|import socket") -Message "The follow-on runner must delegate process execution to the reviewed shell-free baseline and remain network-incapable."
    Assert-True -Condition ($crossFollowOnSource -match "patch_is_safe_and_exact" -and $crossFollowOnSource -match "rawPromptOrResponsePersisted") -Message "Follow-on validation must retain strict patch parsing and explicit non-persistence evidence."
    $llama = @($engines.engines | Where-Object { $_.id -eq "llama.cpp" })[0]
    $cuda = @($llama.backends | Where-Object { $_.id -eq "cuda" })[0]
    Assert-Equal -Actual $cuda.status -Expected "validated-exact-profile" -Message "Only the exact llama.cpp CUDA profile should be validated."
    Assert-Equal -Actual ($cuda.profiles -join ",") -Expected "linux-x64-nvidia-rtx5000-16gb" -Message "llama.cpp CUDA evidence should remain bound to the tested RTX 5000 profile."
    Assert-Equal -Actual (@($llama.backends | Where-Object { $_.id -eq "hip" })[0].status) -Expected "validated-exact-profile" -Message "Only the exact llama.cpp HIP profile should be validated."
    $wslDxg = @($llama.backends | Where-Object { $_.id -eq "hip-wsl-dxg" })[0]
    Assert-Equal -Actual $wslDxg.status -Expected "candidate" -Message "WSL2 DXG/HIP evidence must remain candidate-only."
    Assert-Equal -Actual ($wslDxg.profiles -join ",") -Expected "wsl2-ubuntu-24.04-x64-amd-rx7800xt-16gb" -Message "WSL2 DXG/HIP evidence must remain bound to the tested profile."
    Assert-Equal -Actual @($llama.backends | Where-Object { $_.id -eq "vulkan" }).Count -Expected 0 -Message "Failed Vulkan backend must remain documentation-only and absent from the active registry."
    $sycl = @($llama.backends | Where-Object { $_.id -eq "sycl" })[0]
    Assert-Equal -Actual $sycl.status -Expected "candidate" -Message "Intel SYCL should remain candidate-only after partial exact-profile evidence."
    Assert-Equal -Actual ($sycl.profiles -join ",") -Expected "linux-x64-intel-arc-b580-12gb" -Message "Intel SYCL evidence should remain bound to the tested B580 profile."
    $openvino = @($engines.engines | Where-Object { $_.id -eq "openvino-genai" })[0]
    $ipex = @($engines.engines | Where-Object { $_.id -eq "ipex-llm" })[0]
    $lmStudio = @($engines.engines | Where-Object { $_.id -eq "lm-studio" })[0]
    Assert-Equal -Actual $openvino.status -Expected "candidate" -Message "OpenVINO GenAI should remain candidate-only after bounded B580 evidence."
    Assert-Equal -Actual ($openvino.backends[0].profiles -join ",") -Expected "linux-x64-intel-arc-b580-12gb,windows-x64-intel-arc-b580-12gb" -Message "OpenVINO evidence should remain bound to the tested Linux and Windows B580 profiles."
    Assert-Equal -Actual $ipex.status -Expected "retired" -Message "Archived IPEX-LLM should be retired."
    Assert-True -Condition ($lmStudio.status -eq "optional-external-api" -and -not $lmStudio.redistributionAllowedByHaven42 -and -not $lmStudio.embeddingAllowedByHaven42) -Message "LM Studio must remain optional, API-only, and unbundled."
    $candidateScriptNames = @(Get-ChildItem -LiteralPath (Join-Path $repoRoot "scripts") -File -Recurse | Select-Object -ExpandProperty Name)
    Assert-True -Condition (-not (($candidateScriptNames -join "`n") -match '(?i)(ipex|openvino|sycl|lm-studio|vulkan)')) -Message "Retired, parked, optional, and failed engines must not ship scripts or harnesses."
    $engineDoc = Get-Content -LiteralPath $engineDocPath -Raw
    foreach ($marker in @("provider contract", "failed candidates leave documentation only", "Parked", "Optional external API", "Retired")) {
        Assert-True -Condition ($engineDoc -match [regex]::Escape($marker)) -Message "Inference engine architecture should retain marker: $marker"
    }

    $capabilities = Get-Content -LiteralPath (Join-Path $repoRoot "config/capabilities.json") -Raw
    $workflows = Get-Content -LiteralPath (Join-Path $repoRoot "config/workflows.json") -Raw
    Assert-True -Condition ($capabilities -notmatch 'audio\.music\.create|media\.video\.create') -Message "Documentation-only media candidates must not enter the capability registry."
    Assert-True -Condition ($workflows -notmatch 'audio\.music\.create|media\.video\.create') -Message "Documentation-only media candidates must not enter the workflow registry."

    $python = Get-Command python -ErrorAction SilentlyContinue
    Assert-True -Condition ($null -ne $python) -Message "Python 3 is required for quantization planner tests."
    $selfTest = @(& $python.Source $plannerPath --self-test 2>&1)
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "Quantization planner self-test should pass."
    Assert-True -Condition (($selfTest -join "`n") -match "3 cases") -Message "Quantization planner should exercise all selection decisions."
    $crossRunnerTests = Invoke-NativeCapture -FilePath $python.Source -Arguments @($crossRunnerTestsPath)
    Assert-Equal -Actual $crossRunnerTests.ExitCode -Expected 0 -Message "Cross-accelerator runner security and parser tests should pass. Output: $($crossRunnerTests.Output)"
    Assert-True -Condition ($crossRunnerTests.Output -match "Ran 20 tests" -and $crossRunnerTests.Output -notmatch "skipped=") -Message "Cross-accelerator hostile coverage should remain complete and skip-free."
    $crossFollowOnTests = Invoke-NativeCapture -FilePath $python.Source -Arguments @($crossFollowOnTestsPath)
    Assert-Equal -Actual $crossFollowOnTests.ExitCode -Expected 0 -Message "Cross-accelerator follow-on security tests should pass. Output: $($crossFollowOnTests.Output)"
    Assert-True -Condition ($crossFollowOnTests.Output -match "Ran 8 tests" -and $crossFollowOnTests.Output -notmatch "skipped=") -Message "Follow-on hostile coverage should remain complete and skip-free."
    $profileText = @(& $python.Source $plannerPath profile --storage-root $repoRoot --context-tokens 16384 --concurrency 1 --workload-lane tool-use 2>&1) -join "`n"
    Assert-Equal -Actual $LASTEXITCODE -Expected 0 -Message "OS-aware quantization profile should run."
    $profile = $profileText | ConvertFrom-Json
    Assert-Equal -Actual $profile.schemaVersion -Expected 1 -Message "Quantization profile should be schema v1."
    Assert-True -Condition ($profile.privacy.localOnlyHardwareValuesIncluded -and -not $profile.privacy.persistentIdentityValuesIncluded) -Message "Quantization profile should expose local planning values without persistent identity fields."
    Assert-Equal -Actual $profile.target.workloadLane -Expected "tool-use" -Message "Quantization profile should preserve the requested lane."

    foreach ($imageTest in @("scripts/test-local-image-candidate-profiles.py", "scripts/test-local-image-provider-process-lifecycle.py", "scripts/test-local-image-package-boundary.py", "scripts/test-generative-media-candidate-contract.py", "scripts/test-quantized-artifact-lifecycle.py")) {
        $imageTestOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot $imageTest))
        Assert-Equal -Actual $imageTestOutput.ExitCode -Expected 0 -Message "Local image security test should pass: $imageTest. Output: $($imageTestOutput.Output)"
    }

    foreach ($energyTest in @("scripts/test-alpha2-model-energy-measurement.py", "scripts/test-import-alpha2-model-energy-log.py", "scripts/test-finalize-amd-adrenalin-soak.py", "scripts/test-electricity-rate-cost.py", "scripts/test-electricity-rate-updater.py", "scripts/test-electricity-rate-service.py")) {
        $energyTestOutput = Invoke-NativeCapture -FilePath $python.Source -Arguments @((Join-Path $repoRoot $energyTest))
        Assert-Equal -Actual $energyTestOutput.ExitCode -Expected 0 -Message "Model-energy and electricity-rate test should pass: $energyTest. Output: $($energyTestOutput.Output)"
    }

    foreach ($wrapper in @("scripts/get-quantization-profile.ps1", "scripts/get-quantization-profile.linux.sh", "scripts/get-quantization-profile.macos.sh", "scripts/plan-model-quantization.ps1", "scripts/plan-model-quantization.linux.sh", "scripts/plan-model-quantization.macos.sh")) {
        Assert-True -Condition (Test-Path -LiteralPath (Join-Path $repoRoot $wrapper)) -Message "OS-aware quantization wrapper should exist: $wrapper"
    }

    foreach ($doc in @("docs/local-image-provider-onboarding.md", "docs/local-image-native-validation-packet.md", "docs/local-audio-provider-candidates.md", "docs/local-video-provider-candidates.md", "docs/generative-media-consent-policy.md", "docs/hardware-adaptive-quantization.md", "docs/quantized-artifact-native-validation-packet.md", "docs/inference-engine-architecture.md", "examples/inference-engine-validation.md", "examples/cross-accelerator-model-validation.md")) {
        $content = Get-Content -LiteralPath (Join-Path $repoRoot $doc) -Raw
        Assert-True -Condition ($content -notmatch "\b(10\.\d{1,3}\.\d{1,3}\.\d{1,3}|192\.168\.\d{1,3}\.\d{1,3}|172\.(1[6-9]|2\d|3[0-1])\.\d{1,3}\.\d{1,3})\b") -Message "Roadmap evidence should not contain private endpoints: $doc"
        Assert-True -Condition ((Get-Content -LiteralPath (Join-Path $repoRoot "config/wiki-sync.tsv") -Raw) -match [regex]::Escape($doc)) -Message "Roadmap foundation doc should be mapped to the wiki: $doc"
    }
}

if ($failed) {
    $runStopwatch.Stop()
    Write-Host "Test run failed. Tier=$Tier; $testCount tests executed; $skippedCount skipped; $([math]::Round($runStopwatch.Elapsed.TotalSeconds, 2)) seconds." -ForegroundColor Red
    exit 1
}

Write-TestReceipt
$runStopwatch.Stop()
Write-Host "Test run passed. Tier=$Tier; $testCount tests executed; $skippedCount skipped; $([math]::Round($runStopwatch.Elapsed.TotalSeconds, 2)) seconds." -ForegroundColor Green
exit 0
