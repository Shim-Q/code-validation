# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

# the discovery of the files is not placed in a BeforeDiscovery block, the script analyzer would report the test cases as unused
$validationRoot = Split-Path -Path $PSScriptRoot -Parent
$context = & (Join-Path -Path $validationRoot -ChildPath 'Get-ValidationContext.ps1') -Include @('*.yml', '*.yaml')

# only the yaml files in a '.pipelines' folder are pipelines
$testCases = foreach ($file in $context.Files) {
  $relativePath = [System.IO.Path]::GetRelativePath($context.Root, $file.FullName) -replace '\\', '/'

  if ("/$($relativePath)" -match '/\.pipelines/(.+)$') {
    @{
      FilePath     = $file.FullName
      PipelinePath = $Matches[1]
      RelativePath = $relativePath
    }
  }
}

Describe 'Pipeline validation | <RelativePath>' -Tag @('QA') -ForEach $testCases {
  BeforeAll {
    Import-Module -Name (Join-Path -Path $PSScriptRoot -ChildPath 'PipelineRules.psm1') -Force
  }

  It 'Is not an empty file' {
    if (-not (Get-Item -Path $FilePath).Length) {
      throw 'The file is empty. Add the content or remove the file'
    }
  }

  It 'Is in the folder of its pipeline and has the name of that folder, the templates are in a sub folder' {
    $segments = $PipelinePath -split '/'
    if ($segments.Count -eq 1) {
      $pipelineName = [System.IO.Path]::GetFileNameWithoutExtension($PipelinePath)
      throw "Every pipeline has its own folder in the .pipelines folder. Move the file to [.pipelines/$($pipelineName)/$($PipelinePath)]"
    }

    if ($segments.Count -eq 2) {
      $fileName = [System.IO.Path]::GetFileNameWithoutExtension($segments[1])
      Should-BeString -Actual $fileName -Expected $segments[0] -CaseSensitive -Because 'the pipeline has the name of its folder'
    }
  }

  It 'Complies with the custom rules' {
    $content = @(Get-Content -Path $FilePath)
    $results = foreach ($rule in @('Measure-PipelineInlineScript', 'Measure-PipelineSecretVariable')) {
      @(& $rule -Content $content).ForEach{ "`n  $($_ -replace '^(line \d+):', "`$1: [$($rule)]")" }
    }

    # an exception is used instead of an assertion, this keeps every finding readable on its own line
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
