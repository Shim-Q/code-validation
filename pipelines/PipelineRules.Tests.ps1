# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

# every rule has a bad and a good sample in the 'rule_samples' folder, named '<rule>.bad.txt' and '<rule>.good.txt'
$rulePath = Join-Path -Path $PSScriptRoot -ChildPath 'PipelineRules.psm1'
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
    SamplePath = $_.FullName
  }
}

Describe 'Pipeline rules' -Tag @('Rules') {
  BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'PipelineRules.psm1') -Force
  }

  It 'Has a bad and a good sample for the rule <Rule>' -ForEach $ruleCases {
    $samplePath = Join-Path -Path $PSScriptRoot -ChildPath 'rule_samples'

    foreach ($kind in @('bad', 'good')) {
      Test-Path -Path (Join-Path -Path $samplePath -ChildPath "$($Rule).$($kind).txt") | Should-BeTrue -Because "the [$($kind)] sample is required"
    }
  }

  It 'Gives the expected result for the sample <SampleName>' -ForEach $sampleCases {
    $findings = @(& $Rule -Content @(Get-Content -Path $SamplePath))

    if ($Kind -eq 'bad') {
      $findings.Count | Should-BeGreaterThan -Expected 0 -Because 'the bad sample should be reported by the rule'
    } else {
      $findings -join ', ' | Should-BeEmptyString -Because 'the good sample should not be reported by the rule'
    }
  }
}
