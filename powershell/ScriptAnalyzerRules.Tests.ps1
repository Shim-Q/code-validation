# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

# every rule has a bad and a good sample in the 'rule_samples' folder, named '<rule>.bad.txt' and '<rule>.good.txt'
$rulePath = Join-Path -Path $PSScriptRoot -ChildPath 'ScriptAnalyzerRules.psm1'
$samplePath = Join-Path -Path $PSScriptRoot -ChildPath 'rule_samples'

$ruleAst = [System.Management.Automation.Language.Parser]::ParseFile($rulePath, [ref] $null, [ref] $null)
$isRule = { ($args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst]) -and ($args[0].Name -like 'Measure-*') }

# the result is wrapped in an array, the ForEach method of the returned list does not return anything
$ruleCases = @($ruleAst.FindAll($isRule, $false)).ForEach{
  @{
    Rule = $_.Name
  }
}

$sampleCases = @(Get-ChildItem -Path $samplePath -Filter '*.txt').ForEach{
  $rule, $kind = $_.BaseName -split '\.'

  @{
    Kind       = $kind
    Rule       = $rule
    SampleName = $_.BaseName
  }
}

Describe 'Script analyzer rules' -Tag @('Rules') {
  BeforeAll {
    $rulePath = Join-Path -Path $PSScriptRoot -ChildPath 'ScriptAnalyzerRules.psm1'
    $samplePath = Join-Path -Path $PSScriptRoot -ChildPath 'rule_samples'

    # the samples are placed in the folder structure of a module, the module rules only act on the source files of a module
    foreach ($sample in (Get-ChildItem -Path $samplePath -Filter '*.txt')) {
      $folder = [System.IO.Path]::Combine($TestDrive, $sample.BaseName, 'Public', 'Functions')
      New-Item -Path $folder -ItemType Directory -Force > $null
      Copy-Item -Path $sample.FullName -Destination (Join-Path -Path $folder -ChildPath 'Get-Sample.ps1')
    }

    # all samples are analyzed in one run, this is a lot faster than a run for every sample
    $script:sampleFindings = @(Invoke-ScriptAnalyzer -Path "$($TestDrive)" -Recurse -CustomRulePath $rulePath)
  }

  It 'Has a bad and a good sample for the rule <Rule>' -ForEach $ruleCases {
    $samplePath = Join-Path -Path $PSScriptRoot -ChildPath 'rule_samples'

    foreach ($kind in @('bad', 'good')) {
      Test-Path -Path (Join-Path -Path $samplePath -ChildPath "$($Rule).$($kind).txt") | Should-BeTrue -Because "the [$($kind)] sample is required"
    }
  }

  It 'Can analyze a file without code' {
    $emptyPath = Join-Path -Path $TestDrive -ChildPath 'Get-Empty.ps1'
    Set-Content -Path $emptyPath -Value '# only a comment'

    # an error in one of the rules stops the analysis, which fails this test
    Invoke-ScriptAnalyzer -Path $emptyPath -CustomRulePath $rulePath -ErrorAction Stop > $null
  }

  It 'Gives the expected result for the sample <SampleName>' -ForEach $sampleCases {
    $folder = [System.IO.Path]::Combine($TestDrive, $SampleName, 'Public')
    $findings = $script:sampleFindings.Where{ ($_.RuleName -like "*$($Rule)") -and $_.ScriptPath.StartsWith($folder) }

    if ($Kind -eq 'bad') {
      $findings.Count | Should-BeGreaterThan -Expected 0 -Because 'the bad sample should be reported by the rule'
    } else {
      $findings.Message -join ', ' | Should-BeEmptyString -Because 'the good sample should not be reported by the rule'
    }
  }
}
