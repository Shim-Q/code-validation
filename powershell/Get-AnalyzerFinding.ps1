# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Runs the script analyzer for a list of files and saves the findings

  .DESCRIPTION
    Helper of the code validation. The script analyzer sometimes hangs or crashes when it starts, seen with PSScriptAnalyzer 1.25.0
    on PowerShell 7.7. The code validation therefore starts this script in its own process, with a time limit and a retry.

    The findings are saved as json. The output file is only written when all files are analyzed.

  .PARAMETER InputPath
    Path of a text file with the full path of a file to analyze on every line

  .PARAMETER OutputPath
    Path of the json file to save the findings in
#>
#Requires -Version 7.4
#Requires -Modules @{ ModuleName = 'PSScriptAnalyzer'; ModuleVersion = '1.24.0' }
[CmdletBinding()]
[OutputType([System.Void])]
param (
  [Parameter(Mandatory)]
  [ValidateScript({ Test-Path -Path $_ -PathType Leaf }, ErrorMessage = '[{0}] is not an existing file')]
  [System.String] $InputPath,

  [Parameter(Mandatory)]
  [ValidateNotNullOrEmpty()]
  [System.String] $OutputPath
)

begin {
  $ErrorActionPreference = 'Stop'
}

process {
  $settings = Import-PowerShellDataFile -Path (Join-Path -Path $PSScriptRoot -ChildPath 'PSScriptAnalyzerSettings.psd1')
  $settings['CustomRulePath'] = [System.IO.Path]::Combine($PSScriptRoot, 'ScriptAnalyzerRules.psm1')

  $findings = foreach ($file in (Get-Content -Path $InputPath).Where{ $_ }) {
    @(Invoke-ScriptAnalyzer -Path $file -Settings $settings).Where{ $_.Severity -ne 'Information' }.ForEach{
      [PSCustomObject]@{
        Line     = $_.Line
        Message  = $_.Message
        Path     = $file
        RuleName = $_.RuleName -replace '^.*\\'
      }
    }
  }

  ConvertTo-Json -InputObject @($findings) | Set-Content -Path $OutputPath
}
