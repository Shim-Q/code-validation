# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Installs the PowerShell modules the code validation needs, when they are missing

  .DESCRIPTION
    Used by the code validation pipeline. Installs Pester and PSScriptAnalyzer from the PowerShell Gallery for the current user,
    when the required version is not on the agent yet. An agent which cannot reach the PowerShell Gallery needs these modules
    in its image.

    The Bicep CLI is not installed by this script, it has to be on the agent.

  .PARAMETER Module
    The modules to install, as a hashtable with the name of the module as key and the minimum version as value
#>
#Requires -Version 7.4
[CmdletBinding()]
[OutputType([System.Void])]
param (
  [Parameter()]
  [ValidateNotNull()]
  [System.Collections.Hashtable] $Module = @{
    Pester           = '6.0.0'
    PSScriptAnalyzer = '1.24.0'
  }
)

begin {
  $InformationPreference = 'Continue'
  $ErrorActionPreference = 'Stop'
}

process {
  foreach ($name in $Module.Keys) {
    $minimumVersion = [System.Version] $Module[$name]
    $installed = @(Get-Module -Name $name -ListAvailable).Where{ $_.Version -ge $minimumVersion }

    if ($installed) {
      Write-Information -MessageData "The module [$($name)] is available with version [$($installed[0].Version)]"
    } else {
      Write-Information -MessageData "Installing the module [$($name)] with at least version [$($minimumVersion)]"
      $installArgs = @{
        Name            = $name
        Repository      = 'PSGallery'
        Scope           = 'CurrentUser'
        TrustRepository = $true
        Version         = "[$($minimumVersion), )"
      }

      Install-PSResource @installArgs
    }
  }

  if (-not (Get-Command -Name 'bicep' -CommandType Application -ErrorAction Ignore)) {
    Write-Warning -Message 'The Bicep CLI is not found on this agent, the validation of Bicep files will fail'
  }
}
