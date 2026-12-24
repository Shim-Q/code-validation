# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Custom rules that enforce the coding guidelines for Azure Pipelines

  .DESCRIPTION
    Every exported 'Measure-*' function is a rule. A rule receives the lines of a yaml file and returns a message for every
    finding, which starts with the line number.

    The rules read the text of the file, they do not parse the yaml.
#>

#region: settings
# an inline script with more lines than this belongs in a script file
$script:maxInlineScriptLine = 5

# keys of which the value is an inline script
$script:inlineScriptKey = '^(\s*)(-\s+)?(bash|inline|inlineScript|powershell|pwsh|script):\s*[|>][+-]?\s*$'

# a variable with a name which ends with one of these words holds a secret
$script:secretName = '\w*(apikey|connectionstring|password|secret|token)'
#endregion: settings

function Measure-PipelineInlineScript {
  <#
    .SYNOPSIS
      A script of more than a few lines is not written inline
    .DESCRIPTION
      Reports an inline script (pwsh, powershell, bash, script, inline or inlineScript) with more lines than the maximum. A
      script in a file in the 'scripts' folder of the pipeline is validated and can be run and tested outside the pipeline.
    .PARAMETER Content
      The lines of the yaml file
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
      if ($Content[$index] -match $script:inlineScriptKey) {
        # the script is every following line which is indented deeper than the key
        $indent = $Matches[1].Length + $Matches[2].Length
        $lineCount = 0

        for ($next = $index + 1; $next -lt $Content.Count; $next++) {
          $line = $Content[$next]

          if ($line.Trim()) {
            if (($line.Length - $line.TrimStart().Length) -le $indent) {
              break
            }

            $lineCount++
          }
        }

        if ($lineCount -gt $script:maxInlineScriptLine) {
          "line $($index + 1): the inline script has [$($lineCount)] lines, place a script of more than [$($script:maxInlineScriptLine)] lines in a file in the scripts folder"
        }
      }
    }
  }
}

function Measure-PipelineSecretVariable {
  <#
    .SYNOPSIS
      A secret is not stored as a value in a pipeline
    .DESCRIPTION
      Reports a variable or parameter of which the name ends with password, secret, token, apikey or connectionstring and which
      has a constant value. A secret is read from a key vault or a secret variable, so the value starts with '$'.
    .PARAMETER Content
      The lines of the yaml file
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
    $isConstant = { ($args[0].Trim() -replace '^[''"]|[''"]$') -notmatch '^(\$|$)' }

    for ($index = 0; $index -lt $Content.Count; $index++) {
      $line = $Content[$index]
      $name = $null
      $value = $null

      if ($line -match "^\s*(-\s+)?name:\s*['`"]?($($script:secretName))['`"]?\s*$") {
        # a variable in the list notation, the value is on the next line
        $name = $Matches[2]
        if (($index + 1 -lt $Content.Count) -and ($Content[$index + 1] -match '^\s*value:\s*(.*)$')) {
          $value = $Matches[1]
        }
      } elseif ($line -match "^\s*(-\s+)?($($script:secretName)):\s*(.*)$") {
        $name = $Matches[2]
        $value = $Matches[4]
      }

      if (($null -ne $value) -and (& $isConstant $value)) {
        "line $($index + 1): the variable [$($name)] holds a secret as a constant value, read it from a key vault or a secret variable"
      }
    }
  }
}

Export-ModuleMember -Function 'Measure-*'
