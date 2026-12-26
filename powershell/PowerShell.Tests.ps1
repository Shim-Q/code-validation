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
      # without valid json in the module info file there is no function prefix to check, the check of the schema reports that file
      $infoPath = Join-Path -Path $module.FullName -ChildPath "$($module.Name).json"
      $hasModuleInfo = (Test-Path -Path $infoPath -PathType Leaf) -and (Test-Json -Path $infoPath -ErrorAction Ignore)

      @{
        Config        = $config
        HasModuleInfo = $hasModuleInfo
        InfoPath      = $infoPath
        ModuleName    = $module.Name
        ModulePath    = $module.FullName
        RelativePath  = [System.IO.Path]::GetRelativePath($projectRoot, $module.FullName)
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

    # an exception is used instead of an assertion, this keeps every path readable on its own line
    if ($unexpected) {
      $report = $unexpected.ForEach{ "`n  $([System.IO.Path]::GetRelativePath($ProjectRoot, $_.FullName))" } -join ''
      throw "[$($unexpected.Count)] name(s) are not snake_case. Use lowercase letters and digits with a _ between the words, like [setup_guide] or [setup_guide.md]:$($report)"
    }
  }
}

Describe 'Module structure | <RelativePath>' -Tag @('QA') -ForEach $moduleCases {
  It 'Has a module name with PascalCasing' {
    if ($ModuleName -cnotmatch '^([A-Z][a-z0-9]+)+$') {
      throw "The module name [$($ModuleName)] is not PascalCase. Start every word with one capital and use no other characters than letters and digits, like [DiskReport] or [DscConfig]"
    }
  }

  It 'Has a module info file which complies with the schema' {
    if (-not (Test-Path -Path $InfoPath -PathType Leaf)) {
      throw "The file [$($ModuleName).json] is missing, the module build skips a module without it. Add the file to the root of the module, with at least [majorVersion, author, companyName, copyright, description]"
    }

    # the errors are collected instead of shown, so the report has every mistake and not only the first one
    $schemaPath = Join-Path -Path $PSScriptRoot -ChildPath 'module_schema.json'
    $isValid = Test-Json -Path $InfoPath -SchemaFile $schemaPath -ErrorVariable 'schemaErrors' -ErrorAction SilentlyContinue

    if (-not $isValid) {
      $report = $schemaErrors.ForEach{ "`n  $($_.Exception.Message -replace '^The JSON is not valid with the schema: ') $($_.Exception.InnerException.Message)".TrimEnd() } -join ''
      throw "The file [$($ModuleName).json] is not correct. The majorVersion is a whole number like [1], the functionPrefix is PascalCase like [Tst]:$($report)"
    }
  }

  It 'Has a function prefix in the module info file when RequireFunctionPrefix is on' {
    if ($Config.RequireFunctionPrefix -and $HasModuleInfo) {
      $functionPrefix = (Get-Content -Path $InfoPath -Raw -ErrorAction Stop | ConvertFrom-Json).functionPrefix

      $functionPrefix | Should-NotBeEmptyString -Because "RequireFunctionPrefix is on, so [$($ModuleName).json] needs a functionPrefix"
    }
  }

  It 'Has the function prefix of the module info file in the name of every function' {
    if ($HasModuleInfo) {
      $functionPrefix = (Get-Content -Path $InfoPath -Raw -ErrorAction Stop | ConvertFrom-Json).functionPrefix
    }

    if ($functionPrefix) {
      # a function file has the name of its function, the capital after the prefix is the start of the noun
      $functionPaths = @('Public', 'Private').ForEach{ Join-Path -Path $ModulePath -ChildPath $_ -AdditionalChildPath 'Functions' }
      $functionFiles = @(Get-ChildItem -Path $functionPaths -Filter '*.ps1' -Recurse -ErrorAction Ignore)
      $unexpected = $functionFiles.Where{ $_.BaseName -cnotmatch "^[A-Za-z]+-$($functionPrefix)[A-Z]" }

      if ($unexpected) {
        $report = $unexpected.ForEach{ "`n  $([System.IO.Path]::GetRelativePath($ModulePath, $_.FullName))" } -join ''
        throw "The noun of every function should start with the function prefix [$($functionPrefix)], like [Get-$($functionPrefix)Report]. Rename the function and its file:$($report)"
      }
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

    if ($unexpected) {
      $report = $unexpected.ForEach{ "`n  $($_)" } -join ''
      throw "The root of a module can only have [$($expected -join ', ')], with the same capitals. Move, rename or remove:$($report)"
    }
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

    if ($unexpected) {
      $report = $unexpected.ForEach{ "`n  $([System.IO.Path]::GetRelativePath($ModulePath, $_.FullName))" } -join ''
      throw "Public can only have the folder [Functions], Private can only have the folders [Classes, Functions]. Move, rename or remove:$($report)"
    }
  }

  It 'Has no empty folders, place a placeholder.txt in a folder which has no content yet' {
    $emptyFolders = @(Get-ChildItem -Path $ModulePath -Recurse -Force -Directory).Where{ -not (Get-ChildItem -Path $_.FullName -Force) }

    if ($emptyFolders) {
      $report = $emptyFolders.ForEach{ "`n  $([System.IO.Path]::GetRelativePath($ModulePath, $_.FullName))" } -join ''
      throw "Git does not save an empty folder. Add a placeholder.txt or remove the folder:$($report)"
    }
  }

  It 'Has no module or manifest files, these are created by the module build' {
    $generated = @(Get-ChildItem -Path $ModulePath -Recurse -Force -Include @('*.psd1', '*.psm1')).Where{ $_.FullName -notmatch '[\\/](files|lib)[\\/]' }

    if ($generated) {
      $report = $generated.ForEach{ "`n  $([System.IO.Path]::GetRelativePath($ModulePath, $_.FullName))" } -join ''
      throw "The module build creates the .psd1 and .psm1 files. Remove them from the source of the module:$($report)"
    }
  }
}

Describe 'Code validation | <RelativePath>' -Tag @('QA') -ForEach $testCases {
  It 'Is not an empty file' {
    if (-not (Get-Item -Path $FilePath).Length) {
      throw 'The file is empty. Add the content or remove the file'
    }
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
    if ($hasBom) {
      throw 'The file starts with a byte order mark (BOM). Save it as UTF-8 without BOM. In VS Code, click the encoding in the status bar, choose Save with Encoding and then UTF-8'
    }

    # the strict decoder throws when the file contains bytes which are not valid UTF-8
    $decoder = [System.Text.UTF8Encoding]::new($false, $true)
    try {
      $decoder.GetString($bytes) > $null
    } catch [System.Text.DecoderFallbackException] {
      $line = @($bytes[0..$_.Exception.Index] -eq 10).Count + 1
      throw "The file is not saved as UTF-8, the first wrong character is on line [$($line)]. In VS Code, click the encoding in the status bar, choose Reopen with Encoding and the current encoding (often Windows 1252), and then Save with Encoding and UTF-8"
    }
  }

  It 'Contains no tabs' {
    $lines = @(Select-String -Path $FilePath -Pattern '\t').LineNumber

    if ($lines) {
      throw "The file has a tab on line(s) [$($lines -join ', ')]. Replace it with spaces"
    }
  }

  It 'Contains no non-breaking spaces' {
    $lines = @(Select-String -Path $FilePath -Pattern "$([System.Char] 0x00A0)").LineNumber

    if ($lines) {
      throw "The file has a non-breaking space on line(s) [$($lines -join ', ')]. It looks like a normal space and often comes from copied text, replace it with a normal space"
    }
  }

  It 'Has a file name in the Verb-Noun format with PascalCasing, or the name of the class for a class file of a module' {
    $fileName = Split-Path -Path $FilePath -Leaf

    if ($FilePath -match '[\\/](Public|Private)[\\/]Classes[\\/]') {
      if ($fileName -cnotmatch '^([A-Z][a-z0-9]+)+\.ps1$') {
        throw "The file name [$($fileName)] is not PascalCase. Use the name of the class in the file, like [DiskReport.ps1]"
      }
    } elseif ($fileName -like '*.ps1' -and $fileName -notlike '*.Tests.ps1') {
      $verb = $fileName.Split('-')[0]

      if ($fileName -cnotmatch '^[A-Z][A-Za-z]+-([A-Z][a-z0-9]+)+\.ps1$') {
        throw "The file name [$($fileName)] is not in the Verb-Noun format with PascalCasing. Use an approved verb (see Get-Verb), a dash and a noun, like [Get-DiskReport.ps1] or [Get-DscConfig.ps1]"
      } elseif ((Get-Verb).Verb -cnotcontains $verb) {
        throw "The file name [$($fileName)] starts with [$($verb)], which is not an approved verb. Run Get-Verb for the list of approved verbs"
      }
    } else {
      if ($fileName -cnotmatch '^([A-Z][a-z0-9]+)+(\.Tests\.ps1|\.psm1)$') {
        throw "The file name [$($fileName)] is not PascalCase. Start every word with one capital and use no dashes or underscores, like [DiskReport.Tests.ps1] or [DiskReport.psm1]"
      }
    }
  }
}
