# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    PSScriptAnalyzer settings for every repository which is validated with the code validation repository

  .DESCRIPTION
    Used by the code validation (Invoke-CodeValidation.ps1) and by the PowerShell extension of VS Code. All default rules are used,
    except the excluded ones, together with the custom rules which enforce the coding guidelines.

    The path of the custom rules is relative to a repository which is cloned next to the code validation repository, that is
    the folder the PowerShell extension works from. The code validation itself replaces it with the full path.

    Excluded rules:
      PSUseApprovedVerbs             duplicate of the custom rule Measure-FunctionName
      PSUseBOMForUnicodeEncodedFile  files are saved as UTF-8 without BOM
      PSUseSingularNouns             plural nouns are accepted

    PSUseCorrectCasing is not enabled, it intermittently fails with a NullReferenceException (PSScriptAnalyzer 1.25.0)
#>
@{
  CustomRulePath      = @(
    '../code-validation/powershell/ScriptAnalyzerRules.psm1'
  )
  ExcludeRules        = @(
    'PSUseApprovedVerbs'
    'PSUseBOMForUnicodeEncodedFile'
    'PSUseSingularNouns'
  )
  IncludeDefaultRules = $true
  Rules               = @{
    PSAlignAssignmentStatement                = @{
      CheckHashtable = $true
      Enable         = $true
    }
    PSAvoidLongLines                          = @{
      Enable            = $true
      MaximumLineLength = 350
    }
    PSAvoidSemicolonsAsLineTerminators        = @{
      Enable = $true
    }
    PSAvoidUsingDoubleQuotesForConstantString = @{
      Enable = $true
    }
    PSPlaceCloseBrace                         = @{
      Enable             = $true
      IgnoreOneLineBlock = $true
      NewLineAfter       = $false
      NoEmptyLineBefore  = $true
    }
    PSPlaceOpenBrace                          = @{
      Enable             = $true
      IgnoreOneLineBlock = $true
      NewLineAfter       = $true
      OnSameLine         = $true
    }
    PSUseConsistentIndentation                = @{
      Enable              = $true
      IndentationSize     = 2
      Kind                = 'space'
      PipelineIndentation = 'IncreaseIndentationForFirstPipeline'
    }
    PSUseConsistentWhitespace                 = @{
      CheckInnerBrace                         = $true
      CheckOpenBrace                          = $true
      CheckOpenParen                          = $true
      CheckOperator                           = $true
      CheckParameter                          = $true
      CheckPipe                               = $true
      CheckPipeForRedundantWhitespace         = $true
      CheckSeparator                          = $true
      Enable                                  = $true
      IgnoreAssignmentOperatorInsideHashTable = $true
    }
  }
}
