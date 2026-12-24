# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Validates the code in a repository against the coding guidelines

  .DESCRIPTION
    Runs the Pester tests in the folders 'powershell', 'bicep' and 'pipelines' of this repository against the repository in
    ValidationPath. That repository does not contain any validation code itself.

    PowerShell  every ps1 and psm1 file is validated with PSScriptAnalyzer (default rules and the custom rules) and is checked
                on encoding, tabs, non-breaking spaces and file name. The structure of the repository and of the modules is
                validated as well.
    Bicep       every bicep file is validated with the Bicep linter and with the custom rules, every bicepparam file with the
                custom rules.
    Pipelines   every yml and yaml file in a '.pipelines' folder is validated with the custom rules.

    The custom rules have their own tests, with a bad and a good sample for every rule in the 'rule_samples' folders. These
    run when this repository itself is validated.

    The script ends with exit code 1 when the validation fails.

  .PARAMETER Path
    The file(s) to validate, which have to be in ValidationPath. When omitted, all files in ValidationPath are validated.

  .PARAMETER TestResultPath
    Path of the file to save the test results in, in the NUnit format. Used by the pipeline to publish the results.

  .PARAMETER ValidationPath
    The root folder of the repository to validate. When omitted, this repository itself is validated.

  .EXAMPLE
    ./Invoke-CodeValidation.ps1

    Validates this repository and runs the tests of the rules

  .EXAMPLE
    ./code-validation/Invoke-CodeValidation.ps1 -ValidationPath ./my-repository

    Validates all files in the repository next to this one

  .EXAMPLE
    ./code-validation/Invoke-CodeValidation.ps1 -ValidationPath ./my-repository -Path ./my-repository/src/scripts/Get-Something.ps1

    Validates a single file
#>
#Requires -Version 7.4
#Requires -Modules @{ ModuleName = 'Pester'; ModuleVersion = '6.0.0' }
#Requires -Modules @{ ModuleName = 'PSScriptAnalyzer'; ModuleVersion = '1.24.0' }
[CmdletBinding()]
[OutputType([System.Void])]
param (
  [Parameter()]
  [ValidateScript({ Test-Path -Path $_ -PathType Leaf }, ErrorMessage = '[{0}] is not an existing file')]
  [System.String[]] $Path,

  [Parameter()]
  [ValidateNotNullOrEmpty()]
  [System.String] $TestResultPath,

  [Parameter()]
  [ValidateScript({ Test-Path -Path $_ -PathType Container }, ErrorMessage = '[{0}] is not an existing folder')]
  [System.String] $ValidationPath = $PSScriptRoot
)

begin {
  $InformationPreference = 'Continue'
  $ErrorActionPreference = 'Stop'
}

process {
  $root = (Resolve-Path -Path $ValidationPath).ProviderPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar)
  $ENV:CODE_VALIDATION_ROOT = $root

  if ($Path) {
    $selectedFiles = (Resolve-Path -Path $Path).ProviderPath
    $outside = $selectedFiles.Where{ -not $_.StartsWith("$($root)$([System.IO.Path]::DirectorySeparatorChar)", [System.StringComparison]::OrdinalIgnoreCase) }

    if ($outside) {
      Write-Error -Message "The file(s) [$($outside -join ', ')] are not in the validation path [$($root)]" -ErrorAction Stop
    }

    $ENV:CODE_VALIDATION_PATH = $selectedFiles -join [System.IO.Path]::PathSeparator
  }

  # the tests of the rules themselves only run when this repository is validated as a whole, or when the rules are validated
  $tags = [System.Collections.Generic.List[System.String]] @('QA')
  if (($root -eq $PSScriptRoot) -and ((-not $Path) -or ($Path -like '*Rules*'))) {
    $tags.Add('Rules')
  }

  $pesterOptions = @{
    Filter = @{
      Tag = $tags.ToArray()
    }
    Output = @{
      Verbosity = 'Normal'
    }
    Run    = @{
      FailOnNullOrEmptyForEach = $false
      PassThru                 = $true
      Path                     = @('powershell', 'bicep', 'pipelines').ForEach{ Join-Path -Path $PSScriptRoot -ChildPath $_ }
    }
    Should = @{
      ErrorAction = 'Continue'
    }
  }

  if ($TestResultPath) {
    $pesterOptions['TestResult'] = @{
      Enabled      = $true
      OutputFormat = 'NUnitXml'
      OutputPath   = $TestResultPath
    }
  }

  Write-Information -MessageData "Validating [$($root)]"
  $result = Invoke-Pester -Configuration (New-PesterConfiguration -Hashtable $pesterOptions)

  if ($result.TotalCount -eq 0) {
    Write-Warning -Message 'No files were validated'
  } elseif ($result.Result -eq 'Passed') {
    Write-Information -MessageData 'Code validation passed'
  } else {
    Write-Information -MessageData "Code validation failed for [$($result.FailedCount)] test(s)"
    $validationFailed = $true
  }
}

end {
  if ($validationFailed) {
    # with 'pwsh -File' the exit code of the exit statement is lost after a Pester run, so it is also set on the host
    $Host.SetShouldExit(1)
    exit 1
  }
}

clean {
  $ENV:CODE_VALIDATION_PATH = $null
  $ENV:CODE_VALIDATION_ROOT = $null
}
