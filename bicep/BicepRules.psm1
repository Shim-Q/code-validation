# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Custom rules that enforce the coding guidelines for Bicep, on top of the Bicep linter

  .DESCRIPTION
    Every exported 'Measure-*' function is a rule. A rule receives the lines of a file and returns a message for every finding,
    which starts with the line number.

    The rules read the text of the file, they do not compile it. They expect the declarations (param, var, resource, module,
    output) to start at the first position of a line, which is how the Bicep formatter writes them.
#>

#region: settings
# keywords which start a declaration, the decorators above a declaration belong to it
$script:declarationKeyword = '^(assert|extension|func|import|metadata|module|output|param|resource|targetScope|type|var)\b'

# a module from a registry is referenced with an exact version
$script:exactVersion = '^\d+\.\d+\.\d+$'

# a comment line of only dashes, which starts a new part in a parameter file
$script:partDivider = '^//\s*-{3,}\s*$'
#endregion: settings

function Measure-BicepModuleVersion {
  <#
    .SYNOPSIS
      A module from a registry has an exact version and a public module is an Azure Verified Module
    .DESCRIPTION
      Reports a module reference to a registry ('br:' or 'br/') of which the tag is not an exact version, like '0.11.1'. A
      floating tag gives a different deployment without a change in the code.

      Reports a module from the public registry which is not an Azure Verified Module ('br/public:avm/...').
    .PARAMETER Content
      The lines of the Bicep file
  #>
  [CmdletBinding()]
  [OutputType([System.String[]])]
  param (
    [Parameter(Mandatory)]
    [AllowEmptyCollection()]
    [AllowEmptyString()]
    [System.String[]] $Content
  )

  process {
    for ($index = 0; $index -lt $Content.Count; $index++) {
      if ($Content[$index] -match "^module\s+(\w+)\s+'(br[:/][^']+)'") {
        $name = $Matches[1]
        $reference = $Matches[2]
        $tag = $reference.Substring($reference.LastIndexOf(':') + 1)

        if ($tag -notmatch $script:exactVersion) {
          "line $($index + 1): the module [$($name)] has no exact version, like '0.11.1', in the reference [$($reference)]"
        }

        if (($reference -match '^(br/public:|br:mcr\.microsoft\.com/bicep/)') -and ($reference -notmatch '^(br/public:|br:mcr\.microsoft\.com/bicep/)avm/')) {
          "line $($index + 1): the module [$($name)] is a public module which is not an Azure Verified Module"
        }
      }
    }
  }
}

function Measure-BicepParameterDescription {
  <#
    .SYNOPSIS
      Every parameter has a description
    .DESCRIPTION
      Reports a parameter without the decorator '@description()', or '@sys.description()', above it. The description is shown
      to the person who fills in the parameter file.
    .PARAMETER Content
      The lines of the Bicep file
  #>
  [CmdletBinding()]
  [OutputType([System.String[]])]
  param (
    [Parameter(Mandatory)]
    [AllowEmptyCollection()]
    [AllowEmptyString()]
    [System.String[]] $Content
  )

  process {
    $decoratorText = ''

    for ($index = 0; $index -lt $Content.Count; $index++) {
      $line = $Content[$index]

      if ($line -match $script:declarationKeyword) {
        if (($Matches[1] -eq 'param') -and ($decoratorText -notmatch '@(sys\.)?description\(')) {
          "line $($index + 1): the parameter [$(($line -split '\s+')[1])] has no @description()"
        }

        $decoratorText = ''
      } elseif ($line.StartsWith('@') -or $decoratorText) {
        # a decorator can span several lines, everything up to the declaration belongs to it
        $decoratorText += $line
      }
    }
  }
}

function Measure-BicepParameterFileOrder {
  <#
    .SYNOPSIS
      The parameters in each part of a parameter file are in alphabetical order
    .DESCRIPTION
      Reports a parameter assignment in a bicepparam file which comes after a parameter with a name later in the alphabet.

      A divider, which is a comment line of only dashes like '// ----------', starts a new part with its own order. A file
      without a divider is one part.
    .PARAMETER Content
      The lines of the bicepparam file
  #>
  [CmdletBinding()]
  [OutputType([System.String[]])]
  param (
    [Parameter(Mandatory)]
    [AllowEmptyCollection()]
    [AllowEmptyString()]
    [System.String[]] $Content
  )

  process {
    $previous = $null

    for ($index = 0; $index -lt $Content.Count; $index++) {
      if ($Content[$index] -match $script:partDivider) {
        $previous = $null
      } elseif ($Content[$index] -match '^param\s+(\w+)\s*=') {
        $name = $Matches[1]

        if (($null -ne $previous) -and ([System.String]::Compare($name, $previous, [System.StringComparison]::OrdinalIgnoreCase) -lt 0)) {
          "line $($index + 1): the parameter [$($name)] should be placed before [$($previous)], the parameters are in alphabetical order"
        }

        $previous = $name
      }
    }
  }
}

function Measure-BicepTargetScope {
  <#
    .SYNOPSIS
      A file which deploys something has an explicit target scope
    .DESCRIPTION
      Reports a Bicep file with a resource or module declaration and no 'targetScope'. Without it the scope is a resource
      group, which is not visible to the reader of a landing zone deployment with several scopes.
    .PARAMETER Content
      The lines of the Bicep file
  #>
  [CmdletBinding()]
  [OutputType([System.String[]])]
  param (
    [Parameter(Mandatory)]
    [AllowEmptyCollection()]
    [AllowEmptyString()]
    [System.String[]] $Content
  )

  process {
    $hasDeployment = [System.Boolean] $Content.Where{ $_ -match '^(module|resource)\s' }
    $hasScope = [System.Boolean] $Content.Where{ $_ -match '^targetScope\s*=' }

    if ($hasDeployment -and (-not $hasScope)) {
      'line 1: the file deploys resources or modules and has no explicit targetScope'
    }
  }
}

Export-ModuleMember -Function 'Measure-*'
