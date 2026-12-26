# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

# the discovery of the files is not placed in a BeforeDiscovery block, the script analyzer would report the test cases as unused
$validationRoot = Split-Path -Path $PSScriptRoot -Parent
$context = & (Join-Path -Path $validationRoot -ChildPath 'Get-ValidationContext.ps1') -Include @('*.bicep', '*.bicepparam')

$testCases = $context.Files.ForEach{
  @{
    FilePath     = $_.FullName
    RelativePath = [System.IO.Path]::GetRelativePath($context.Root, $_.FullName)
    Rules        = ($_.Extension -eq '.bicepparam') ? @('Measure-BicepParameterFileOrder') : @('Measure-BicepModuleVersion', 'Measure-BicepParameterDescription', 'Measure-BicepTargetScope')
  }
}

# the configuration is only checked when there is something to validate with it
$configCases = if ($context.Files) {
  @{
    ProjectRoot = $context.Root
  }
}

$deploymentCases = $context.Files.Where{ $_.Name -eq 'main.bicep' }.ForEach{
  @{
    FolderPath   = $_.DirectoryName
    RelativePath = [System.IO.Path]::GetRelativePath($context.Root, $_.DirectoryName)
  }
}

Describe 'Bicep configuration' -Tag @('QA') -ForEach $configCases {
  It 'Uses a bicepconfig.json which is equal to the one of the code validation' {
    # Bicep uses the first bicepconfig.json it finds in the folder of the file or in a folder above it
    $folder = [System.IO.DirectoryInfo]::new($ProjectRoot)
    while (($null -ne $folder) -and (-not (Test-Path -Path (Join-Path -Path $folder.FullName -ChildPath 'bicepconfig.json') -PathType Leaf))) {
      $folder = $folder.Parent
    }

    if ($null -eq $folder) {
      throw "There is no bicepconfig.json. Copy [bicep/bicepconfig.json] of the code validation to the folder above [$($ProjectRoot)]"
    }

    $expected = (Get-Content -Path (Join-Path -Path $PSScriptRoot -ChildPath 'bicepconfig.json') -Raw) -replace '\r'
    $actual = (Get-Content -Path (Join-Path -Path $folder.FullName -ChildPath 'bicepconfig.json') -Raw) -replace '\r'

    if ($actual -cne $expected) {
      if ($folder.FullName -eq $ProjectRoot) {
        throw 'The repository has its own bicepconfig.json, which is different from the one of the code validation. Remove it from the repository, Bicep then uses the one in the folder above it'
      }

      throw "The bicepconfig.json in [$($folder.FullName)] is different from the one of the code validation. Replace it with a copy of [bicep/bicepconfig.json] of the code validation"
    }
  }
}

Describe 'Bicep structure | <RelativePath>' -Tag @('QA') -ForEach $deploymentCases {
  It 'Has a README.md next to main.bicep, which describes the purpose, parameters and outputs of the deployment' {
    if (-not (Test-Path -Path (Join-Path -Path $FolderPath -ChildPath 'README.md') -PathType Leaf)) {
      throw 'The folder has a main.bicep but no README.md. Add a README.md which describes the purpose, parameters and outputs of the deployment'
    }
  }
}

Describe 'Bicep validation | <RelativePath>' -Tag @('QA') -ForEach $testCases {
  BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'BicepRules.psm1') -Force
  }

  It 'Is not an empty file' {
    if (-not (Get-Item -Path $FilePath).Length) {
      throw 'The file is empty. Add the content or remove the file'
    }
  }

  It 'Complies with the Bicep linter' {
    $bicep = Get-Command -Name 'bicep' -CommandType Application -ErrorAction Ignore | Select-Object -First 1
    Should-BeTrue -Actual ($null -ne $bicep) -Because 'the Bicep CLI should be installed and in the path'

    # the linter also reports the errors of the compiler, the result is always written as sarif
    $output = & $bicep.Source lint --diagnostics-format sarif $FilePath 2> $null
    $results = @(($output -join "`n" | ConvertFrom-Json).runs.results).Where{ $_ }

    # an exception is used instead of an assertion, this keeps every finding readable on its own line
    if ($results) {
      # the findings of a bicepparam file also include the ones of the bicep file it uses, so every finding has a file name
      $report = $results.ForEach{
        $location = $_.locations[0].physicalLocation
        $fileName = Split-Path -Path ([System.Uri] $location.artifactLocation.uri).LocalPath -Leaf
        "`n  $($fileName) line $($location.region.startLine): [$($_.ruleId)] $($_.message.text)"
      } -join ''
      throw "The Bicep linter reported [$($results.Count)] finding(s):$($report)"
    }
  }

  It 'Complies with the custom rules' {
    $content = @(Get-Content -Path $FilePath)
    $results = foreach ($rule in $Rules) {
      @(& $rule -Content $content).ForEach{ "`n  $($_ -replace '^(line \d+):', "`$1: [$($rule)]")" }
    }

    if ($results) {
      throw "The custom rules reported [$(@($results).Count)] finding(s):$($results -join '')"
    }
  }

  It 'Contains no tabs' {
    $lines = @(Select-String -Path $FilePath -Pattern '\t').LineNumber

    if ($lines) {
      throw "The file has a tab on line(s) [$($lines -join ', ')]. Replace it with spaces"
    }
  }
}
