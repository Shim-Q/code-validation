# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

# the discovery of the files is not placed in a BeforeDiscovery block, the script analyzer would report the test cases as unused
$validationRoot = Split-Path -Path $PSScriptRoot -Parent
$context = & (Join-Path -Path $validationRoot -ChildPath 'Get-ValidationContext.ps1') -Include @('*.ps1', '*.psm1')
$projectRoot = $context.Root
$config = $context.Config
$files = $context.Files

# the script analyzer sometimes hangs or crashes when it starts, so it runs in its own process with a time limit and a retry
$findings = @()
$isAnalyzed = $false

if ($files) {
  $inputPath = [System.IO.Path]::GetTempFileName()
  $outputPath = [System.IO.Path]::GetTempFileName()
  $analyzerPath = Join-Path -Path $PSScriptRoot -ChildPath 'Get-AnalyzerFinding.ps1'
  $timeout = 30000 + (3000 * $files.Count)
  $files.FullName > $inputPath

  $processArgs = @{
    ArgumentList = @('-NoProfile', '-File', "`"$($analyzerPath)`"", '-InputPath', "`"$($inputPath)`"", '-OutputPath', "`"$($outputPath)`"")
    FilePath     = (Get-Process -Id $PID).Path
    PassThru     = $true
  }

  # a hidden window only exists on Windows, on Linux and macOS the parameter is not supported
  if ($IsWindows) {
    $processArgs['WindowStyle'] = 'Hidden'
  }

  for ($attempt = 1; ($attempt -le 3) -and (-not $isAnalyzed); $attempt++) {
    Clear-Content -Path $outputPath
    $process = Start-Process @processArgs

    if (-not $process.WaitForExit($timeout)) {
      $process.Kill()
    }

    # the output file is only written when the analysis is complete
    if ((Get-Item -Path $outputPath).Length -gt 0) {
      $findings = @(Get-Content -Path $outputPath -Raw | ConvertFrom-Json)
      $isAnalyzed = $true
    }
  }

  Remove-Item -Path @($inputPath, $outputPath)
}

$testCases = $files.ForEach{
  $filePath = $_.FullName

  @{
    FilePath     = $filePath
    Findings     = $findings.Where{ $_.Path -eq $filePath }
    IsAnalyzed   = $isAnalyzed
    RelativePath = [System.IO.Path]::GetRelativePath($projectRoot, $filePath)
  }
}

# every sub folder of a module path is the source of a module, which is built with the module build (.build/Build-Module.ps1)
$moduleCases = foreach ($modulePath in $config.ModulePath) {
  $moduleRoot = Join-Path -Path $projectRoot -ChildPath $modulePath

  foreach ($module in @(Get-ChildItem -Path $moduleRoot -Directory -ErrorAction Ignore)) {
    $prefix = "$($module.FullName)$([System.IO.Path]::DirectorySeparatorChar)"

    if ((-not $context.IsSelected) -or $files.Where{ $_.FullName.StartsWith($prefix) }) {
      @{
        Config       = $config
        ModuleName   = $module.Name
        ModulePath   = $module.FullName
        RelativePath = [System.IO.Path]::GetRelativePath($projectRoot, $module.FullName)
      }
    }
  }
}

$structureCases = @(
  @{
    Config      = $config
    ProjectRoot = $projectRoot
  }
)

Describe 'Project structure' -Tag @('QA') -ForEach $structureCases {
  It 'Has folders and markdown files with a snake_case name' {
    # the folders starting with a '.' are owned by tools and the content of a module follows the layout of the module build
    $unexpected = @(Get-ChildItem -Path $ProjectRoot -Recurse).Where{
      $relativePath = [System.IO.Path]::GetRelativePath($ProjectRoot, $_.FullName) -replace '\\', '/'
      $segments = $relativePath -split '/'
      $isExcluded = [System.Boolean] $segments.Where{ $_.StartsWith('.') -or ($_ -in $Config.ExcludeFolder) }
      $isExcludedPath = [System.Boolean] @($Config.ExcludePath).Where{ $_ -and (($relativePath -eq $_) -or $relativePath.StartsWith("$($_)/")) }
      $isModuleContent = [System.Boolean] $Config.ModulePath.Where{ $relativePath.StartsWith("$($_)/") }
      $isChecked = ($_.PSIsContainer -or ($_.Extension -eq '.md')) -and ($_.Name -cnotin $Config.AllowedName)

      $isChecked -and (-not $isExcluded) -and (-not $isExcludedPath) -and (-not $isModuleContent) -and ($_.Name -cnotmatch '^[a-z0-9]+(_[a-z0-9]+)*(\.md)?$')
    }

    $unexpected.FullName -join ', ' | Should-BeEmptyString
  }
}

Describe 'Module structure | <RelativePath>' -Tag @('QA') -ForEach $moduleCases {
  It 'Has a module name with PascalCasing' {
    $ModuleName | Should-MatchString -Expected '^([A-Z][a-z0-9]+)+$' -CaseSensitive
  }

  It 'Has a module info file which complies with the schema' {
    $infoPath = Join-Path -Path $ModulePath -ChildPath "$($ModuleName).json"
    $schemaPath = Join-Path -Path $PSScriptRoot -ChildPath 'module_schema.json'

    Test-Path -Path $infoPath -PathType Leaf | Should-BeTrue -Because "the module build skips a module without [$($ModuleName).json]"
    Test-Json -Path $infoPath -SchemaFile $schemaPath -ErrorAction Stop | Should-BeTrue
  }

  It 'Has a function prefix in the module info file when RequireFunctionPrefix is on' {
    if ($Config.RequireFunctionPrefix) {
      $infoPath = Join-Path -Path $ModulePath -ChildPath "$($ModuleName).json"
      $functionPrefix = (Get-Content -Path $infoPath -Raw -ErrorAction Stop | ConvertFrom-Json).functionPrefix

      $functionPrefix | Should-NotBeEmptyString -Because "RequireFunctionPrefix is on, so [$($ModuleName).json] needs a functionPrefix"
    }
  }

  It 'Has the function prefix of the module info file in the name of every function' {
    $infoPath = Join-Path -Path $ModulePath -ChildPath "$($ModuleName).json"
    $functionPrefix = (Get-Content -Path $infoPath -Raw -ErrorAction Stop | ConvertFrom-Json).functionPrefix

    if ($functionPrefix) {
      # a function file has the name of its function, the capital after the prefix is the start of the noun
      $functionPaths = @('Public', 'Private').ForEach{ Join-Path -Path $ModulePath -ChildPath $_ -AdditionalChildPath 'Functions' }
      $functionFiles = @(Get-ChildItem -Path $functionPaths -Filter '*.ps1' -Recurse -ErrorAction Ignore)
      $unexpected = $functionFiles.Where{ $_.BaseName -cnotmatch "^[A-Za-z]+-$($functionPrefix)[A-Z]" }

      $unexpected.FullName -join ', ' | Should-BeEmptyString -Because "the noun of every function should start with [$($functionPrefix)]"
    }
  }

  It 'Has valid json in the optional private data file' {
    $privateDataPath = Join-Path -Path $ModulePath -ChildPath 'PrivateData.json'

    if (Test-Path -Path $privateDataPath -PathType Leaf) {
      Test-Json -Path $privateDataPath -ErrorAction Stop | Should-BeTrue
    }
  }

  It 'Only has the expected files and folders in the root' {
    $expected = @('files', 'lib', 'Private', 'PrivateData.json', 'Public', 'README.md', "$($ModuleName).json")
    $unexpected = @(Get-ChildItem -Path $ModulePath -Force).Name.Where{ $_ -cnotin $expected }

    $unexpected -join ', ' | Should-BeEmptyString
  }

  It 'Only has a Functions folder in Public, and only Classes and Functions folders in Private' {
    # Public/Classes is a legacy part of the build layout, every class goes in Private/Classes
    $allowedFolders = @{
      Private = @('Classes', 'Functions')
      Public  = @('Functions')
    }

    $unexpected = foreach ($parent in $allowedFolders.Keys) {
      $parentPath = Join-Path -Path $ModulePath -ChildPath $parent
      @(Get-ChildItem -Path $parentPath -Force -ErrorAction Ignore).Where{ (-not $_.PSIsContainer) -or ($_.Name -cnotin $allowedFolders[$parent]) }
    }

    $unexpected.FullName -join ', ' | Should-BeEmptyString
  }

  It 'Has no empty folders, place a placeholder.txt in a folder which has no content yet' {
    $emptyFolders = @(Get-ChildItem -Path $ModulePath -Recurse -Force -Directory).Where{ -not (Get-ChildItem -Path $_.FullName -Force) }

    $emptyFolders.FullName -join ', ' | Should-BeEmptyString
  }

  It 'Has no module or manifest files, these are created by the module build' {
    $generated = @(Get-ChildItem -Path $ModulePath -Recurse -Force -Include @('*.psd1', '*.psm1')).Where{ $_.FullName -notmatch '[\\/](files|lib)[\\/]' }

    $generated.FullName -join ', ' | Should-BeEmptyString
  }
}

Describe 'Code validation | <RelativePath>' -Tag @('QA') -ForEach $testCases {
  It 'Is not an empty file' {
    (Get-Item -Path $FilePath).Length | Should-BeGreaterThan -Expected 0
  }

  It 'Complies with the script analyzer rules' {
    Should-BeTrue -Actual $IsAnalyzed -Because 'the script analyzer should give a result, it did not respond in 3 attempts'

    # an exception is used instead of an assertion, this keeps every finding readable on its own line
    if ($Findings) {
      $report = $Findings.ForEach{ "`n  line $($_.Line): [$($_.RuleName)] $($_.Message)" } -join ''
      throw "The script analyzer reported [$($Findings.Count)] finding(s):$($report)"
    }
  }

  It 'Is saved as UTF-8 without BOM' {
    $bytes = [System.IO.File]::ReadAllBytes($FilePath)
    $bom = [System.BitConverter]::ToString($bytes[0..2])

    # UTF-8, UTF-16 LE and UTF-16 BE
    $hasBom = ($bom -eq 'EF-BB-BF') -or $bom.StartsWith('FF-FE') -or $bom.StartsWith('FE-FF')
    Should-BeFalse -Actual $hasBom -Because 'the file should not start with a byte order mark'

    # the strict decoder throws when the file contains bytes which are not valid UTF-8
    $decoder = [System.Text.UTF8Encoding]::new($false, $true)
    $decoder.GetString($bytes) > $null
  }

  It 'Contains no tabs' {
    Should-NotMatchString -Actual "$(Get-Content -Path $FilePath -Raw)" -Expected '\t'
  }

  It 'Contains no non-breaking spaces' {
    Should-NotMatchString -Actual "$(Get-Content -Path $FilePath -Raw)" -Expected "$([System.Char] 0x00A0)"
  }

  It 'Has a file name in the Verb-Noun format with PascalCasing, or the name of the class for a class file of a module' {
    $fileName = Split-Path -Path $FilePath -Leaf

    if ($FilePath -match '[\\/](Public|Private)[\\/]Classes[\\/]') {
      $fileName | Should-MatchString -Expected '^([A-Z][a-z0-9]+)+\.ps1$' -CaseSensitive
    } elseif ($fileName -like '*.ps1' -and $fileName -notlike '*.Tests.ps1') {
      $fileName | Should-MatchString -Expected '^[A-Z][A-Za-z]+-([A-Z][a-z0-9]+)+\.ps1$' -CaseSensitive
      (Get-Verb).Verb -ccontains $fileName.Split('-')[0] | Should-BeTrue -Because 'the file name should start with an approved verb'
    } else {
      $fileName | Should-MatchString -Expected '^([A-Z][a-z0-9]+)+(\.Tests\.ps1|\.psm1)$' -CaseSensitive
    }
  }
}
