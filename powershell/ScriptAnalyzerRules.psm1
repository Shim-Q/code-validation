# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Custom PSScriptAnalyzer rules that enforce the team coding guidelines

  .DESCRIPTION
    Every exported 'Measure-*' function is a PSScriptAnalyzer rule. The rules that receive a ScriptBlockAst only act on the root of
    the file and search the complete tree from there, so every finding is reported exactly once.

    The thresholds used by the readability rules are defined at the top of this file.
#>

#region: settings
# a command with more named parameters than this should be splatted
$script:maxInlineParameter = 4

# a single line command (with more than two parameters) or a single line pipeline longer than this should be split
$script:maxInlineLength = 150

# a pipeline with more elements than this should not be written on a single line
$script:maxInlinePipelineElement = 3

# type names which are accepted without the full .NET name, 'ordered' and 'ref' only work in their short form
$script:allowedTypeAlias = @('ordered', 'PSCustomObject', 'ref')

# output types which are too generic for the functions of a reusable module
$script:genericOutputType = '^(System\.Management\.Automation\.)?(PSCustomObject|PSObject)$|^(System\.)?Object$'

# commands and methods of which the double quoted strings are messages, the variables in them should be within brackets
$script:messageCommand = @('Write-Debug', 'Write-Error', 'Write-Information', 'Write-Verbose', 'Write-Warning')
$script:messageMethod = @('ShouldContinue', 'ShouldProcess')
#endregion: settings

$script:approvedVerbs = (Get-Verb).Verb
$script:automaticVariableNames = @((Get-Variable).Name) + @('_', 'args', 'input', 'LASTEXITCODE', 'Matches', 'PSItem', 'PSStyle')
$script:namespace = 'System.Management.Automation.Language'

#region: internal functions
function ConvertTo-DiagnosticRecord {
  <#
    .SYNOPSIS
      Creates the record which is returned to PSScriptAnalyzer
    .DESCRIPTION
      Internal function which creates a DiagnosticRecord with the severity 'Warning' for the given extent
    .PARAMETER Extent
      The location in the script the message is about
    .PARAMETER Message
      The message to show
    .PARAMETER RuleName
      Name of the rule which reports the message
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNull()]
    [System.Management.Automation.Language.IScriptExtent] $Extent,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.String] $Message,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.String] $RuleName
  )

  process {
    [Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord]@{
      Extent   = $Extent
      Message  = $Message
      RuleName = $RuleName
      Severity = 'Warning'
    }
  }
}

function Find-Ast {
  <#
    .SYNOPSIS
      Finds all nodes of the given type
    .DESCRIPTION
      Internal function which searches the complete tree below the given node for nodes of the given type(s)
    .PARAMETER Ast
      The node to start the search from
    .PARAMETER TypeName
      Name(s) of the type to search for, without the namespace
  #>
  [CmdletBinding()]
  [OutputType([System.Management.Automation.Language.Ast[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNull()]
    [System.Management.Automation.Language.Ast] $Ast,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.String[]] $TypeName
  )

  process {
    $fullNames = $TypeName.ForEach{ "$($script:namespace).$($_)" }
    $predicate = { $args[0].GetType().FullName -in $fullNames }.GetNewClosure()

    return $Ast.FindAll($predicate, $true)
  }
}

function Get-ExpectedTypeName {
  <#
    .SYNOPSIS
      Returns the full .NET name of a type which is not written in full
    .DESCRIPTION
      Internal function which compares the type as written with the full name of the .NET type. Returns the expected name when they
      differ and nothing when the type is written correctly, is unknown or is an accepted alias.
    .PARAMETER TypeName
      The type as written in the script
  #>
  [CmdletBinding()]
  [OutputType([System.String])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNull()]
    [System.Management.Automation.Language.ITypeName] $TypeName
  )

  process {
    if ($TypeName -is [System.Management.Automation.Language.ArrayTypeName]) {
      return Get-ExpectedTypeName -TypeName $TypeName.ElementType
    }

    if ($TypeName -is [System.Management.Automation.Language.GenericTypeName]) {
      Get-ExpectedTypeName -TypeName $TypeName.TypeName
      foreach ($argument in $TypeName.GenericArguments) {
        Get-ExpectedTypeName -TypeName $argument
      }

      return
    }

    if ($TypeName.FullName -in $script:allowedTypeAlias) {
      return
    }

    $reflectionType = $TypeName.GetReflectionType()
    if ($null -eq $reflectionType) {
      return
    }

    $expectedName = $reflectionType.FullName -replace '`\d+$', ''
    if ($TypeName.FullName -cne $expectedName) {
      return $expectedName
    }
  }
}

function Get-HelpIssue {
  <#
    .SYNOPSIS
      Returns the issues found in a comment based help
    .DESCRIPTION
      Internal function which validates that the help exists, contains a synopsis and a description and describes exactly the
      parameters which are defined
    .PARAMETER HelpContent
      The help as returned by the GetHelpContent method
    .PARAMETER ObjectName
      Description of the validated object, used in the messages
    .PARAMETER ParameterName
      Name(s) of the defined parameters
  #>
  [CmdletBinding()]
  [OutputType([System.String])]
  param (
    [Parameter()]
    [AllowNull()]
    [System.Management.Automation.Language.CommentHelpInfo] $HelpContent,

    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.String] $ObjectName,

    [Parameter()]
    [AllowEmptyCollection()]
    [System.String[]] $ParameterName = @()
  )

  process {
    if ($null -eq $HelpContent) {
      return "The $($ObjectName) has no comment based help"
    }

    foreach ($section in @('Synopsis', 'Description')) {
      if ([System.String]::IsNullOrWhiteSpace($HelpContent.$section)) {
        "The $($ObjectName) is missing the '.$($section.ToUpper())' help section"
      }
    }

    $documented = @($HelpContent.Parameters.Keys)
    foreach ($name in $ParameterName) {
      if ($documented -notcontains $name) {
        "The parameter '$($name)' is not described in the help of the $($ObjectName)"
      }
    }

    foreach ($name in $documented) {
      if ($ParameterName -notcontains $name) {
        "The help of the $($ObjectName) describes the parameter '$($name)' which does not exist"
      }
    }
  }
}

function Get-LineExtent {
  <#
    .SYNOPSIS
      Returns the extent of a complete line
    .DESCRIPTION
      Internal function which creates the extent of a single line, for the rules which report on a line instead of on a node
    .PARAMETER File
      Path of the file the line is part of
    .PARAMETER Line
      The text of the line
    .PARAMETER LineNumber
      The number of the line in the file
  #>
  [CmdletBinding()]
  [OutputType([System.Management.Automation.Language.ScriptExtent])]
  param (
    [Parameter()]
    [AllowEmptyString()]
    [System.String] $File,

    [Parameter()]
    [AllowEmptyString()]
    [System.String] $Line,

    [Parameter(Mandatory)]
    [System.Int32] $LineNumber
  )

  process {
    $start = [System.Management.Automation.Language.ScriptPosition]::new($File, $LineNumber, 1, $Line)
    $end = [System.Management.Automation.Language.ScriptPosition]::new($File, $LineNumber, $Line.Length + 1, $Line)

    return [System.Management.Automation.Language.ScriptExtent]::new($start, $end)
  }
}

function Get-ScriptFunction {
  <#
    .SYNOPSIS
      Returns the functions defined in a file
    .DESCRIPTION
      Internal function which returns all function definitions, without the methods of classes
    .PARAMETER Ast
      The root of the file
  #>
  [CmdletBinding()]
  [OutputType([System.Management.Automation.Language.FunctionDefinitionAst[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNull()]
    [System.Management.Automation.Language.Ast] $Ast
  )

  process {
    return @(Find-Ast -Ast $Ast -TypeName 'FunctionDefinitionAst').Where{
      $_.Parent -isnot [System.Management.Automation.Language.FunctionMemberAst] -and -not $_.IsFilter
    }
  }
}

function Get-ScriptParamBlock {
  <#
    .SYNOPSIS
      Returns the param blocks of the script file and its functions
    .DESCRIPTION
      Internal function which returns the param block of the file itself and the param blocks of all functions. The param blocks
      of script blocks, like the ones used with ForEach-Object, are not returned.
    .PARAMETER Ast
      The root of the file
  #>
  [CmdletBinding()]
  [OutputType([System.Management.Automation.Language.ParamBlockAst[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNull()]
    [System.Management.Automation.Language.Ast] $Ast
  )

  process {
    return @(Find-Ast -Ast $Ast -TypeName 'ParamBlockAst').Where{
      ($null -eq $_.Parent.Parent) -or ($_.Parent.Parent -is [System.Management.Automation.Language.FunctionDefinitionAst])
    }
  }
}

function Get-ModuleSourceType {
  <#
    .SYNOPSIS
      Returns the type of a module source file
    .DESCRIPTION
      Internal function which returns 'Functions' or 'Classes' when the file is a source file of a module, based on the folder
      structure '<module>/<Public|Private>/<Functions|Classes>'. Nothing is returned for other files.
    .PARAMETER Path
      Path of the file
  #>
  [CmdletBinding()]
  [OutputType([System.String])]
  param (
    [Parameter()]
    [AllowEmptyString()]
    [System.String] $Path
  )

  process {
    if ($Path -match '[\\/](Public|Private)[\\/](?<type>Functions|Classes)[\\/].+\.ps1$') {
      return (Get-Culture).TextInfo.ToTitleCase($Matches['type'].ToLower())
    }
  }
}
#endregion: internal functions

#region: token rules
function Measure-Backtick {
  <#
    .SYNOPSIS
      Avoid backticks as line continuation
    .DESCRIPTION
      Backticks should not be used as line continuation characters, use splatting instead
    .PARAMETER Token
      The tokens of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.Token[]] $Token
  )

  process {
    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($current in $Token) {
      if ($current.Kind -eq [System.Management.Automation.Language.TokenKind]::LineContinuation) {
        $message = 'A backtick is used as line continuation, use splatting instead'
        ConvertTo-DiagnosticRecord -Extent $current.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-CommentStyle {
  <#
    .SYNOPSIS
      Comments should be on their own line and start with a space
    .DESCRIPTION
      Comments at the end of a code line should be avoided and there should be a space between the '#' and the first word
    .PARAMETER Token
      The tokens of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.Token[]] $Token
  )

  process {
    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $commentKind = [System.Management.Automation.Language.TokenKind]::Comment
    $newLineKind = [System.Management.Automation.Language.TokenKind]::NewLine
    $previous = $null

    foreach ($current in $Token) {
      if ($current.Kind -eq $commentKind) {
        $sameLine = ($null -ne $previous) -and ($previous.Extent.EndLineNumber -eq $current.Extent.StartLineNumber)
        if ($sameLine -and ($previous.Kind -ne $newLineKind)) {
          $message = 'The comment is placed at the end of a code line, place it on its own line'
          ConvertTo-DiagnosticRecord -Extent $current.Extent -Message $message -RuleName $ruleName
        }

        if ($current.Text -notmatch '^<#|^#+(\s|$)|^#(region|endregion|requires)\b|^#!') {
          $message = "The comment should have a space between the '#' and the first word"
          ConvertTo-DiagnosticRecord -Extent $current.Extent -Message $message -RuleName $ruleName
        }
      }

      $previous = $current
    }
  }
}

function Measure-RegionFormat {
  <#
    .SYNOPSIS
      Regions should be written as '#region: <name>'
    .DESCRIPTION
      A region starts with '#region: <name>' and is closed with '#endregion: <name>', with the same name
    .PARAMETER Token
      The tokens of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.Token[]] $Token
  )

  process {
    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $commentKind = [System.Management.Automation.Language.TokenKind]::Comment
    $openRegions = [System.Collections.Generic.Stack[System.Management.Automation.Language.Token]]::new()

    foreach ($current in $Token) {
      if (($current.Kind -ne $commentKind) -or ($current.Text -notmatch '^#(end)?region\b')) {
        continue
      }

      $message = $null

      if ($current.Text -cnotmatch '^#(end)?region: \S') {
        $message = "The region should be written as '#region: <name>' or '#endregion: <name>'"
      } elseif ($current.Text -cmatch '^#region') {
        $openRegions.Push($current)
      } elseif ($openRegions.Count -eq 0) {
        $message = "The '#endregion' does not close a region"
      } elseif (($openRegions.Pop().Text -replace '^#region: ').Trim() -cne ($current.Text -replace '^#endregion: ').Trim()) {
        $message = "The name of the '#endregion' should be the same as the name of the region it closes"
      }

      if ($message) {
        ConvertTo-DiagnosticRecord -Extent $current.Extent -Message $message -RuleName $ruleName
      }
    }

    foreach ($region in $openRegions) {
      $message = "The region is not closed with '#endregion: <name>'"
      ConvertTo-DiagnosticRecord -Extent $region.Extent -Message $message -RuleName $ruleName
    }
  }
}
#endregion: token rules

#region: naming rules
function Measure-FunctionName {
  <#
    .SYNOPSIS
      Functions should be named in the Verb-Noun format
    .DESCRIPTION
      Functions should use an approved verb and PascalCasing in the Verb-Noun format, class methods should use PascalCasing. Only
      the first letter of an abbreviation is capitalised, like 'Get-DscConfig'.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($function in (Find-Ast -Ast $ScriptBlockAst -TypeName 'FunctionDefinitionAst')) {
      $name = $function.Name
      $message = $null

      if ($function.Parent -is [System.Management.Automation.Language.FunctionMemberAst]) {
        if ((-not $function.Parent.IsConstructor) -and ($name -cnotmatch '^([A-Z][a-z0-9]+)+$')) {
          $message = "The class method '$($name)' is not using PascalCasing"
        }
      } elseif ($name -cnotmatch '^[A-Z][A-Za-z]+-([A-Z][a-z0-9]+)+$') {
        $message = "The function '$($name)' is not using the Verb-Noun format with PascalCasing"
      } elseif ($script:approvedVerbs -cnotcontains $name.Split('-')[0]) {
        $message = "The function '$($name)' is using the non approved verb '$($name.Split('-')[0])'"
      }

      if ($message) {
        ConvertTo-DiagnosticRecord -Extent $function.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-ParameterPascalCase {
  <#
    .SYNOPSIS
      Parameters should be PascalCased
    .DESCRIPTION
      The parameters of a param block should be written in PascalCasing
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($parameter in (Find-Ast -Ast $ScriptBlockAst -TypeName 'ParamBlockAst').Parameters) {
      $name = $parameter.Name.VariablePath.UserPath
      if ($name -cnotmatch '^([A-Z][a-z0-9]+)+$') {
        $message = "The parameter '$($name)' is not using PascalCasing"
        ConvertTo-DiagnosticRecord -Extent $parameter.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-SplatVariableName {
  <#
    .SYNOPSIS
      Splatting variables should end with 'Args'
    .DESCRIPTION
      The hashtable used for splatting should be named '<name>Args', like '$newUserArgs'
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $splattedVariables = @(Find-Ast -Ast $ScriptBlockAst -TypeName 'VariableExpressionAst').Where{ $_.Splatted }

    foreach ($variable in $splattedVariables) {
      $name = $variable.VariablePath.UserPath
      if (($name -notin @('args', 'PSBoundParameters')) -and ($name -cnotmatch 'Args$')) {
        $message = "The splatting variable '$($name)' should be named '<name>Args'"
        ConvertTo-DiagnosticRecord -Extent $variable.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-VariableCamelCase {
  <#
    .SYNOPSIS
      Variables should be camelCased
    .DESCRIPTION
      Variables which are assigned in the code should be written in camelCasing. Parameters and automatic variables are skipped.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $parameterNames = @(Find-Ast -Ast $ScriptBlockAst -TypeName 'ParameterAst').ForEach{ $_.Name.VariablePath.UserPath }
    $variables = [System.Collections.Generic.List[System.Management.Automation.Language.VariableExpressionAst]]::new()

    foreach ($statement in (Find-Ast -Ast $ScriptBlockAst -TypeName @('AssignmentStatementAst', 'ForEachStatementAst'))) {
      if ($statement -is [System.Management.Automation.Language.ForEachStatementAst]) {
        $variables.Add($statement.Variable)
        continue
      }

      # remove the type and attributes in front of the variable, like '[System.String] $name = ...'
      $target = $statement.Left
      while ($target -is [System.Management.Automation.Language.AttributedExpressionAst]) {
        $target = $target.Child
      }

      $candidates = ($target -is [System.Management.Automation.Language.ArrayLiteralAst]) ? $target.Elements : @($target)
      foreach ($candidate in $candidates) {
        if ($candidate -is [System.Management.Automation.Language.VariableExpressionAst]) {
          $variables.Add($candidate)
        }
      }
    }

    foreach ($variable in $variables) {
      $name = ($variable.VariablePath.UserPath -split ':')[-1]
      $skip = $variable.VariablePath.IsDriveQualified -or ($name -in $parameterNames) -or ($name -in $script:automaticVariableNames)

      if ((-not $skip) -and ($name -cnotmatch '^[a-z][a-zA-Z0-9]*$')) {
        $message = "The variable '$($name)' is not using camelCasing"
        ConvertTo-DiagnosticRecord -Extent $variable.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}
#endregion: naming rules

#region: structure rules
function Measure-CmdletBindingUsage {
  <#
    .SYNOPSIS
      Functions and scripts should use CmdletBinding
    .DESCRIPTION
      Every function, and every script with parameters, should have a param block with the [CmdletBinding()] attribute
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    if ($ScriptBlockAst.ParamBlock -and ($ScriptBlockAst.ParamBlock.Attributes.TypeName.Name -notcontains 'CmdletBinding')) {
      $message = 'The script file is missing the [CmdletBinding()] attribute'
      ConvertTo-DiagnosticRecord -Extent $ScriptBlockAst.ParamBlock.Extent -Message $message -RuleName $ruleName
    }

    foreach ($function in (Get-ScriptFunction -Ast $ScriptBlockAst)) {
      $paramBlock = $function.Body.ParamBlock
      if (($null -eq $paramBlock) -or ($paramBlock.Attributes.TypeName.Name -notcontains 'CmdletBinding')) {
        $message = "The function '$($function.Name)' is missing a param block with the [CmdletBinding()] attribute"
        ConvertTo-DiagnosticRecord -Extent $function.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-OutputTypeUsage {
  <#
    .SYNOPSIS
      Functions and scripts should define the OutputType
    .DESCRIPTION
      Every function, and every script with parameters, should define the [OutputType()] attribute. The functions of a reusable
      module (a psm1 file or a source file of a module) should not output a PSCustomObject but a defined class, so the properties
      of the output are known.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $file = "$($ScriptBlockAst.Extent.File)"
    $isModule = ($file -like '*.psm1') -or [System.Boolean] (Get-ModuleSourceType -Path $file)

    if ($ScriptBlockAst.ParamBlock -and ($ScriptBlockAst.ParamBlock.Attributes.TypeName.Name -notcontains 'OutputType')) {
      $message = 'The script file is missing the [OutputType()] attribute'
      ConvertTo-DiagnosticRecord -Extent $ScriptBlockAst.ParamBlock.Extent -Message $message -RuleName $ruleName
    }

    foreach ($function in (Get-ScriptFunction -Ast $ScriptBlockAst)) {
      $outputTypes = @($function.Body.ParamBlock.Attributes).Where{ $_.TypeName.Name -eq 'OutputType' }

      if ($outputTypes.Count -eq 0) {
        $message = "The function '$($function.Name)' is missing the [OutputType()] attribute"
        ConvertTo-DiagnosticRecord -Extent $function.Extent -Message $message -RuleName $ruleName
        continue
      }

      if (-not $isModule) {
        continue
      }

      foreach ($argument in $outputTypes.PositionalArguments) {
        $typeName = ($argument -is [System.Management.Automation.Language.TypeExpressionAst]) ? $argument.TypeName.Name : $argument.Value
        if ($typeName -match $script:genericOutputType) {
          $message = "The module function '$($function.Name)' outputs '$($typeName)', define a class for the output instead"
          ConvertTo-DiagnosticRecord -Extent $argument.Extent -Message $message -RuleName $ruleName
        }
      }
    }
  }
}

function Measure-ParameterOrder {
  <#
    .SYNOPSIS
      Parameters should be in alphabetical order
    .DESCRIPTION
      The parameters of a script file or function should be written in alphabetical order
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $comparison = [System.StringComparison]::OrdinalIgnoreCase

    foreach ($paramBlock in (Get-ScriptParamBlock -Ast $ScriptBlockAst)) {
      $parameters = $paramBlock.Parameters
      for ($index = 1; $index -lt $parameters.Count; $index++) {
        $previousName = $parameters[$index - 1].Name.VariablePath.UserPath
        $currentName = $parameters[$index].Name.VariablePath.UserPath

        if ([System.String]::Compare($previousName, $currentName, $comparison) -gt 0) {
          $message = "The parameter '$($currentName)' should be placed before '$($previousName)', parameters are in alphabetical order"
          ConvertTo-DiagnosticRecord -Extent $parameters[$index].Extent -Message $message -RuleName $ruleName
          break
        }
      }
    }
  }
}

function Measure-ProcessBlock {
  <#
    .SYNOPSIS
      Functions and scripts should have a process block
    .DESCRIPTION
      Every function, and every script with parameters, should at least have a process block. The begin, end and clean blocks are
      optional.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    if ($ScriptBlockAst.ParamBlock -and ($null -eq $ScriptBlockAst.ProcessBlock)) {
      $message = 'The script file should have a process block'
      ConvertTo-DiagnosticRecord -Extent $ScriptBlockAst.ParamBlock.Extent -Message $message -RuleName $ruleName
    }

    foreach ($function in (Get-ScriptFunction -Ast $ScriptBlockAst)) {
      if ($null -eq $function.Body.ProcessBlock) {
        $message = "The function '$($function.Name)' should have a process block"
        ConvertTo-DiagnosticRecord -Extent $function.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-HashtableKeyOrder {
  <#
    .SYNOPSIS
      Hashtable keys should be in alphabetical order
    .DESCRIPTION
      The keys of a hashtable should be written in alphabetical order. Ordered dictionaries ([ordered]) are skipped, because their
      order has a meaning.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $comparison = [System.StringComparison]::OrdinalIgnoreCase

    foreach ($hashtable in (Find-Ast -Ast $ScriptBlockAst -TypeName 'HashtableAst')) {
      $parent = $hashtable.Parent
      $isOrdered = ($parent -is [System.Management.Automation.Language.ConvertExpressionAst]) -and ($parent.Type.TypeName.Name -eq 'ordered')
      $keys = @($hashtable.KeyValuePairs.ForEach{ $_.Item1 })
      $constantKeys = $keys.Where{ $_ -is [System.Management.Automation.Language.StringConstantExpressionAst] }

      if ($isOrdered -or ($keys.Count -ne $constantKeys.Count)) {
        continue
      }

      for ($index = 1; $index -lt $keys.Count; $index++) {
        if ([System.String]::Compare($keys[$index - 1].Value, $keys[$index].Value, $comparison) -gt 0) {
          $message = "The key '$($keys[$index].Value)' should be placed before '$($keys[$index - 1].Value)', keys are in alphabetical order"
          ConvertTo-DiagnosticRecord -Extent $keys[$index].Extent -Message $message -RuleName $ruleName
          break
        }
      }
    }
  }
}
#endregion: structure rules

#region: type rules
function Measure-FullTypeName {
  <#
    .SYNOPSIS
      Types should be written as the full .NET type
    .DESCRIPTION
      Types should be written with the full .NET name, like [System.String] instead of [string]. The [PSCustomObject] alias is
      accepted.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($type in (Find-Ast -Ast $ScriptBlockAst -TypeName @('TypeConstraintAst', 'TypeExpressionAst'))) {
      foreach ($expectedName in (Get-ExpectedTypeName -TypeName $type.TypeName)) {
        $message = "The type '$($type.Extent.Text)' should be written with the full .NET name '$($expectedName)'"
        ConvertTo-DiagnosticRecord -Extent $type.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-ParameterType {
  <#
    .SYNOPSIS
      Parameters should have a type
    .DESCRIPTION
      Every parameter of a script file or function should be defined with a .NET type
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($parameter in (Get-ScriptParamBlock -Ast $ScriptBlockAst).Parameters) {
      $types = @($parameter.Attributes).Where{ $_ -is [System.Management.Automation.Language.TypeConstraintAst] }
      if ($types.Count -eq 0) {
        $message = "The parameter '$($parameter.Name.VariablePath.UserPath)' has no type defined"
        ConvertTo-DiagnosticRecord -Extent $parameter.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}
#endregion: type rules

#region: usage rules
function Measure-FormatUsage {
  <#
    .SYNOPSIS
      Format-* should not be used
    .DESCRIPTION
      The Format-* cmdlets should be avoided, output objects and leave the formatting to the caller
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($command in (Find-Ast -Ast $ScriptBlockAst -TypeName 'CommandAst')) {
      if ($command.GetCommandName() -like 'Format-*') {
        $message = "The command '$($command.GetCommandName())' is used, avoid the 'Format-*' commands"
        ConvertTo-DiagnosticRecord -Extent $command.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-NullRedirection {
  <#
    .SYNOPSIS
      Output should be discarded with '> $null'
    .DESCRIPTION
      Nulling output should be done as '> $null' instead of '| Out-Null' or a cast to [System.Void]
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($node in (Find-Ast -Ast $ScriptBlockAst -TypeName @('CommandAst', 'ConvertExpressionAst'))) {
      $message = $null

      if ($node -is [System.Management.Automation.Language.CommandAst]) {
        if ($node.GetCommandName() -eq 'Out-Null') {
          $message = "Output is discarded with 'Out-Null', use '> `$null' instead"
        }
      } elseif ($node.Type.TypeName.FullName -in @('void', 'System.Void')) {
        $message = "Output is discarded with a cast to void, use '> `$null' instead"
      }

      if ($message) {
        ConvertTo-DiagnosticRecord -Extent $node.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-ThrowUsage {
  <#
    .SYNOPSIS
      Terminating errors should be written with Write-Error
    .DESCRIPTION
      A terminating error is written with 'Write-Error -ErrorAction Stop' instead of 'throw'. Pester test files are skipped, a
      mock may throw to simulate a failure.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if (($null -ne $ScriptBlockAst.Parent) -or ("$($ScriptBlockAst.Extent.File)" -like '*.Tests.ps1')) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($node in (Find-Ast -Ast $ScriptBlockAst -TypeName 'ThrowStatementAst')) {
      $message = "'throw' is used, write a terminating error with 'Write-Error -ErrorAction Stop'"
      ConvertTo-DiagnosticRecord -Extent $node.Extent -Message $message -RuleName $ruleName
    }
  }
}

function Measure-MessageVariable {
  <#
    .SYNOPSIS
      Variables in messages should be placed within brackets
    .DESCRIPTION
      Every variable or sub expression in a message is placed within brackets, like "The file [$($path)] is missing". The
      messages that are checked are the double quoted strings passed to the Write-Error, Write-Warning, Write-Verbose,
      Write-Debug and Write-Information commands and to the ShouldProcess and ShouldContinue methods. Brackets inside a sub
      expression, like an index, do not count.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $bracketChars = [System.Char[]] @('[', ']')

    $strings = @(
      foreach ($node in (Find-Ast -Ast $ScriptBlockAst -TypeName @('CommandAst', 'InvokeMemberExpressionAst'))) {
        if ($node -is [System.Management.Automation.Language.CommandAst]) {
          if ($node.GetCommandName() -in $script:messageCommand) {
            @($node.CommandElements).Where{ $_ -is [System.Management.Automation.Language.ExpandableStringExpressionAst] }
          }
        } elseif ("$($node.Member.Value)" -in $script:messageMethod) {
          @($node.Arguments).Where{ $_ -is [System.Management.Automation.Language.ExpandableStringExpressionAst] }
        }
      }
    )

    foreach ($string in $strings) {
      # the nested expressions are masked, so a bracket inside them (like an index) is not seen as the enclosing bracket
      $chars = $string.Extent.Text.ToCharArray()
      foreach ($nested in $string.NestedExpressions) {
        $start = $nested.Extent.StartOffset - $string.Extent.StartOffset
        for ($index = $start; $index -lt ($start + $nested.Extent.Text.Length); $index++) {
          $chars[$index] = '_'
        }
      }

      $masked = -join $chars

      foreach ($nested in $string.NestedExpressions) {
        $start = $nested.Extent.StartOffset - $string.Extent.StartOffset
        $before = $masked.Substring(0, $start).LastIndexOfAny($bracketChars)
        $after = $masked.IndexOfAny($bracketChars, $start + $nested.Extent.Text.Length)
        $isEnclosed = ($before -ge 0) -and ($masked[$before] -eq '[') -and ($after -ge 0) -and ($masked[$after] -eq ']')

        if (-not $isEnclosed) {
          $message = "The variable '$($nested.Extent.Text)' in the message is not placed within brackets, like '[$($nested.Extent.Text)]'"
          ConvertTo-DiagnosticRecord -Extent $nested.Extent -Message $message -RuleName $ruleName
        }
      }
    }
  }
}

function Measure-ValidateScriptMessage {
  <#
    .SYNOPSIS
      A ValidateScript attribute should have an ErrorMessage
    .DESCRIPTION
      Without an ErrorMessage the user only sees the script block which failed. The [ValidateScript()] attribute should have an
      ErrorMessage which says what is wrong with the value.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($attribute in (Find-Ast -Ast $ScriptBlockAst -TypeName 'AttributeAst')) {
      if ($attribute.TypeName.Name -notmatch '^(System\.Management\.Automation\.)?ValidateScript(Attribute)?$') {
        continue
      }

      # an ErrorMessage without a value or with an empty text is the same as no ErrorMessage
      $messages = @($attribute.NamedArguments).Where{
        ($_.ArgumentName -eq 'ErrorMessage') -and (-not $_.ExpressionOmitted) -and ($_.Argument.Extent.Text -notmatch '^([''"])\s*\1$')
      }

      if ($messages.Count -eq 0) {
        $message = "The [ValidateScript()] attribute has no ErrorMessage, add one like: ErrorMessage = '[{0}] is not an existing file'"
        ConvertTo-DiagnosticRecord -Extent $attribute.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}
#endregion: usage rules

#region: readability rules
function Measure-BlankLineAfterBrace {
  <#
    .SYNOPSIS
      The closing brace of a block should be followed by an empty line
    .DESCRIPTION
      Leave an empty line after the closing brace of a block which spans multiple lines, unless the next line closes another block
      or a region. The closing brace of a hashtable is not checked.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $file = "$($ScriptBlockAst.Extent.File)"
    $lines = $ScriptBlockAst.Extent.Text -split '\r?\n'
    $firstLine = $ScriptBlockAst.Extent.StartLineNumber
    $candidates = [System.Collections.Generic.List[System.Management.Automation.Language.Ast]]::new()
    $containerTypes = @('NamedBlockAst', 'ScriptBlockAst', 'StatementBlockAst', 'TypeDefinitionAst')

    # the last item of a container is followed by the closing brace of that container, so only the other items are checked
    foreach ($container in (Find-Ast -Ast $ScriptBlockAst -TypeName $containerTypes)) {
      if ($container -is [System.Management.Automation.Language.ScriptBlockAst]) {
        $namedBlocks = @($container.DynamicParamBlock, $container.BeginBlock, $container.ProcessBlock, $container.EndBlock, $container.CleanBlock)
        $items = $namedBlocks.Where{ ($null -ne $_) -and (-not $_.Unnamed) }
      } elseif ($container -is [System.Management.Automation.Language.TypeDefinitionAst]) {
        $items = @($container.Members)
      } else {
        $items = @($container.Statements)
      }

      $sorted = @($items | Sort-Object -Property { $_.Extent.StartOffset })
      for ($index = 0; $index -lt ($sorted.Count - 1); $index++) {
        $candidates.Add($sorted[$index])
      }
    }

    foreach ($candidate in $candidates) {
      $extent = $candidate.Extent
      $endOffset = $extent.EndOffset
      $nextLine = "$($lines[$extent.EndLineNumber - $firstLine + 1])"
      $isBlock = ($extent.StartLineNumber -ne $extent.EndLineNumber) -and $extent.Text.EndsWith('}')

      if ((-not $isBlock) -or ($nextLine -match '^\s*([})].*|#endregion\b.*)?$')) {
        continue
      }

      $isHashtable = { ($args[0] -is [System.Management.Automation.Language.HashtableAst]) -and ($args[0].Extent.EndOffset -eq $endOffset) }.GetNewClosure()
      if ($null -eq $candidate.Find($isHashtable, $true)) {
        $lineArgs = @{
          File       = $file
          Line       = $lines[$extent.EndLineNumber - $firstLine]
          LineNumber = $extent.EndLineNumber
        }

        $message = 'Leave an empty line after the closing brace of a block'
        ConvertTo-DiagnosticRecord -Extent (Get-LineExtent @lineArgs) -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-PipelineLength {
  <#
    .SYNOPSIS
      Long pipelines should be split over multiple lines
    .DESCRIPTION
      A pipeline with many elements, or a long pipeline, should not be written as a one-liner. Break the line after the pipe.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($pipeline in (Find-Ast -Ast $ScriptBlockAst -TypeName 'PipelineAst')) {
      $elementCount = $pipeline.PipelineElements.Count
      $singleLine = $pipeline.Extent.StartLineNumber -eq $pipeline.Extent.EndLineNumber
      $length = $pipeline.Extent.Text.Length
      $message = $null

      if ($singleLine -and ($elementCount -gt $script:maxInlinePipelineElement)) {
        $message = "The pipeline has $($elementCount) elements on a single line, break the line after the pipe"
      } elseif ($singleLine -and ($elementCount -gt 1) -and ($length -gt $script:maxInlineLength)) {
        $message = "The pipeline is $($length) characters on a single line, break the line after the pipe"
      }

      if ($message) {
        ConvertTo-DiagnosticRecord -Extent $pipeline.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-SplatUsage {
  <#
    .SYNOPSIS
      Commands with many parameters should use splatting
    .DESCRIPTION
      A command with many parameters, or a long command line, should pass its parameters with splatting instead of on one line
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($command in (Find-Ast -Ast $ScriptBlockAst -TypeName 'CommandAst')) {
      $parameters = $command.CommandElements.Where{ $_ -is [System.Management.Automation.Language.CommandParameterAst] }
      $singleLine = $command.Extent.StartLineNumber -eq $command.Extent.EndLineNumber
      $length = $command.Extent.Text.Length
      $message = $null

      if ($parameters.Count -gt $script:maxInlineParameter) {
        $message = "The command '$($command.GetCommandName())' has $($parameters.Count) parameters, use splatting"
      } elseif ($singleLine -and ($parameters.Count -gt 2) -and ($length -gt $script:maxInlineLength)) {
        $message = "The command '$($command.GetCommandName())' is $($length) characters on a single line, use splatting"
      }

      if ($message) {
        ConvertTo-DiagnosticRecord -Extent $command.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-StatementPerLine {
  <#
    .SYNOPSIS
      Every statement should be on its own line
    .DESCRIPTION
      Multiple statements should not be combined on a single line with a semicolon
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($block in (Find-Ast -Ast $ScriptBlockAst -TypeName @('NamedBlockAst', 'StatementBlockAst'))) {
      $statements = $block.Statements
      for ($index = 1; $index -lt $statements.Count; $index++) {
        if ($statements[$index].Extent.StartLineNumber -eq $statements[$index - 1].Extent.EndLineNumber) {
          $message = 'Multiple statements are placed on a single line, place every statement on its own line'
          ConvertTo-DiagnosticRecord -Extent $statements[$index].Extent -Message $message -RuleName $ruleName
        }
      }
    }
  }
}
#endregion: readability rules

#region: module rules
function Measure-ClassName {
  <#
    .SYNOPSIS
      Classes should be PascalCased
    .DESCRIPTION
      The name of a class or enum should be written in PascalCasing
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($type in (Find-Ast -Ast $ScriptBlockAst -TypeName 'TypeDefinitionAst')) {
      if ($type.Name -cnotmatch '^([A-Z][a-z0-9]+)+$') {
        $message = "The class or enum '$($type.Name)' is not using PascalCasing"
        ConvertTo-DiagnosticRecord -Extent $type.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-ImportModuleUsage {
  <#
    .SYNOPSIS
      Module source files should not import modules
    .DESCRIPTION
      A function or class of a module should not import another module. Define the dependency with '#Requires -Modules', the
      module build adds it to the required modules of the manifest.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if (($null -ne $ScriptBlockAst.Parent) -or (-not (Get-ModuleSourceType -Path "$($ScriptBlockAst.Extent.File)"))) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($command in (Find-Ast -Ast $ScriptBlockAst -TypeName 'CommandAst')) {
      if ($command.GetCommandName() -in @('Import-Module', 'ipmo')) {
        $message = "A module is imported in the source of a module, define the dependency with '#Requires -Modules' instead"
        ConvertTo-DiagnosticRecord -Extent $command.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-PreferenceBlock {
  <#
    .SYNOPSIS
      Module functions should take over the preferences of the caller
    .DESCRIPTION
      A function in a module does not see the preference variables of the script which calls it. Every function of a module
      should copy them in its begin block, with the preference block which reads them from the session state of the caller.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    $sourceType = Get-ModuleSourceType -Path "$($ScriptBlockAst.Extent.File)"
    if (($null -ne $ScriptBlockAst.Parent) -or ($sourceType -ne 'Functions')) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($function in (Get-ScriptFunction -Ast $ScriptBlockAst)) {
      $beginBlock = $function.Body.BeginBlock
      if (($null -eq $beginBlock) -or ($beginBlock.Extent.Text -notmatch 'SessionState\.PSVariable\.GetValue')) {
        $message = "The module function '$($function.Name)' should have the preference block in its begin block, see docs/powershell.md"
        ConvertTo-DiagnosticRecord -Extent $function.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-RequiresPlacement {
  <#
    .SYNOPSIS
      The '#Requires' statement of a module function should be placed below the help
    .DESCRIPTION
      The order in the file of a module function is the help, the '#Requires' statements and then the function. PowerShell does
      not link the help to the function when a '#Requires' statement is placed directly above the help.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    $file = "$($ScriptBlockAst.Extent.File)"
    if (($null -ne $ScriptBlockAst.Parent) -or ((Get-ModuleSourceType -Path $file) -ne 'Functions')) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $lines = $ScriptBlockAst.Extent.Text -split '\r?\n'

    for ($index = 0; $index -lt $lines.Count; $index++) {
      $line = $lines[$index]
      if ($line -match '^\s*(<#|function\s)') {
        break
      }

      if ($line -match '^\s*#requires\b') {
        $extent = Get-LineExtent -File $file -Line $line -LineNumber ($ScriptBlockAst.Extent.StartLineNumber + $index)
        $message = "Place the '#Requires' statement below the help, directly above the function"
        ConvertTo-DiagnosticRecord -Extent $extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-ModuleFileContent {
  <#
    .SYNOPSIS
      Module source files should contain one function or only classes
    .DESCRIPTION
      A file in the 'Functions' folder of a module should contain exactly one function with the same name as the file. A file in
      the 'Classes' folder should only contain classes and enums, of which one has the same name as the file.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    $file = "$($ScriptBlockAst.Extent.File)"
    $sourceType = Get-ModuleSourceType -Path $file
    if (($null -ne $ScriptBlockAst.Parent) -or (-not $sourceType)) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($file)
    $blocks = @($ScriptBlockAst.BeginBlock, $ScriptBlockAst.ProcessBlock, $ScriptBlockAst.EndBlock, $ScriptBlockAst.CleanBlock)
    $statements = @($blocks.Where{ $null -ne $_ }.Statements).Where{ $null -ne $_ }
    $extent = $statements.Count -gt 0 ? $statements[0].Extent : $ScriptBlockAst.Extent
    $functions = $statements.Where{ $_ -is [System.Management.Automation.Language.FunctionDefinitionAst] }
    $types = $statements.Where{ $_ -is [System.Management.Automation.Language.TypeDefinitionAst] }
    $messages = [System.Collections.Generic.List[System.String]]::new()

    if ($ScriptBlockAst.ParamBlock -or ($statements.Count -ne ($functions.Count + $types.Count))) {
      $messages.Add('The module source file contains code outside a function or class')
    }

    if ($sourceType -eq 'Functions') {
      if (($functions.Count -ne 1) -or ($types.Count -gt 0)) {
        $messages.Add("The file should contain exactly one function, found [$($functions.Count)] function(s) and [$($types.Count)] class(es)")
      } elseif ($functions[0].Name -cne $baseName) {
        $messages.Add("The function '$($functions[0].Name)' should have the same name as the file '$($baseName)'")
      }
    } elseif (($functions.Count -gt 0) -or ($types.Count -eq 0)) {
      $messages.Add('The file should only contain classes and enums')
    } elseif ($types.Name -cnotcontains $baseName) {
      $messages.Add("One of the classes should have the same name as the file '$($baseName)'")
    }

    foreach ($message in $messages) {
      ConvertTo-DiagnosticRecord -Extent $extent -Message $message -RuleName $ruleName
    }
  }
}
#endregion: module rules

#region: help rules
function Measure-FunctionHelp {
  <#
    .SYNOPSIS
      Functions should contain a help section
    .DESCRIPTION
      Every function should have a comment based help with a synopsis, a description and a description of every parameter
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    if ($null -ne $ScriptBlockAst.Parent) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName

    foreach ($function in (Get-ScriptFunction -Ast $ScriptBlockAst)) {
      $parameters = @($function.Parameters) + @($function.Body.ParamBlock.Parameters)
      $helpArgs = @{
        HelpContent   = $function.GetHelpContent()
        ObjectName    = "function '$($function.Name)'"
        ParameterName = $parameters.Where{ $null -ne $_ }.ForEach{ $_.Name.VariablePath.UserPath }
      }

      foreach ($message in (Get-HelpIssue @helpArgs)) {
        ConvertTo-DiagnosticRecord -Extent $function.Extent -Message $message -RuleName $ruleName
      }
    }
  }
}

function Measure-ScriptHelp {
  <#
    .SYNOPSIS
      Scripts should contain a help section
    .DESCRIPTION
      Every script file should start with a comment based help with a synopsis, a description and a description of every
      parameter. Files which only define functions or classes, module files and Pester test files are skipped.
    .PARAMETER ScriptBlockAst
      The root of the file to check
  #>
  [CmdletBinding()]
  [OutputType([Microsoft.Windows.PowerShell.ScriptAnalyzer.Generic.DiagnosticRecord[]])]
  param (
    [Parameter(Mandatory)]
    [ValidateNotNullOrEmpty()]
    [System.Management.Automation.Language.ScriptBlockAst] $ScriptBlockAst
  )

  process {
    $file = "$($ScriptBlockAst.Extent.File)"
    if (($null -ne $ScriptBlockAst.Parent) -or ($file -like '*.psm1') -or ($file -like '*.Tests.ps1')) {
      return
    }

    $ruleName = $PSCmdlet.MyInvocation.InvocationName
    $blocks = @($ScriptBlockAst.BeginBlock, $ScriptBlockAst.ProcessBlock, $ScriptBlockAst.EndBlock).Where{ $null -ne $_ }
    $codeStatements = @($blocks.Statements).Where{
      ($null -ne $_) -and
      ($_ -isnot [System.Management.Automation.Language.FunctionDefinitionAst]) -and
      ($_ -isnot [System.Management.Automation.Language.TypeDefinitionAst])
    }

    if (($null -eq $ScriptBlockAst.ParamBlock) -and ($codeStatements.Count -eq 0)) {
      return
    }

    $extent = $ScriptBlockAst.ParamBlock ? $ScriptBlockAst.ParamBlock.Extent : $codeStatements[0].Extent
    $helpContent = $ScriptBlockAst.GetHelpContent()

    if (($null -eq $helpContent) -and ($ScriptBlockAst.Extent.Text -match '(?m)^\s*#requires.*(\r?\n)+\s*<#')) {
      $message = "The '#Requires' statement should be placed below the help of the script file"
      return ConvertTo-DiagnosticRecord -Extent $extent -Message $message -RuleName $ruleName
    }

    $helpArgs = @{
      HelpContent   = $helpContent
      ObjectName    = 'script file'
      ParameterName = @($ScriptBlockAst.ParamBlock.Parameters).Where{ $null -ne $_ }.ForEach{ $_.Name.VariablePath.UserPath }
    }

    foreach ($message in (Get-HelpIssue @helpArgs)) {
      ConvertTo-DiagnosticRecord -Extent $extent -Message $message -RuleName $ruleName
    }
  }
}
#endregion: help rules

Export-ModuleMember -Function Measure-*
