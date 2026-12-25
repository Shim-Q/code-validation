# PowerShell guidelines

The rules for every `.ps1` and `.psm1` file. The built-in rules are configured in `powershell/PSScriptAnalyzerSettings.psd1`, the
custom rules are in `powershell/ScriptAnalyzerRules.psm1`.
## Where code goes

- `src/scripts`: one-off scripts.
- `src/modules_raw/<ModuleName>`: the source of a module, in the layout of the module build (`.build/Build-Module.ps1` in the
  pwsh-modules repository, which uses the same folder name). The build generates the `.psm1` and `.psd1`.

## Modules

```text
src/modules_raw/<ModuleName>/
  <ModuleName>.json      required, see powershell/module_schema.json in code-validation
  PrivateData.json       optional, becomes PrivateData in the manifest
  README.md              optional, documentation for the users of the module
  Public/Functions/      exported functions
  Private/Functions/     internal functions
  Private/Classes/       all classes and enums, also the ones used in the output and parameters of public functions
  lib/<package>/         optional, assemblies
  files/                 optional, copied as is
```

The validation enforces:

- A PascalCase module name and a `<ModuleName>.json` with `majorVersion` (integer), `author`, `companyName`, `copyright` and
  `description`; `functionPrefix` and `releaseNotes` are optional. The build skips a module without this file.
- When the module has a `functionPrefix`, like `Xyz`, the noun of every function, public and private, starts with it:
  `Get-XyzReport`. This prevents that a function has the same name as a function of another module. The prefix is PascalCase, so
  `Xyz` and not `XYZ`. With `RequireFunctionPrefix` in `CodeValidationConfig.psd1` every module needs a prefix.
- Nothing else in the module root, only a `Functions` folder in `Public`, and only `Functions` and `Classes` folders in
  `Private`. Sub folders inside those are allowed. No `.psm1` or `.psd1` in the source.
- No `Public/Classes`: that is a legacy part of the build layout and is not used. Every class goes in
  `Private/Classes`.
- No empty folders: put a `placeholder.txt` in a folder which has no content yet, so the folder exists in git.
- A function file contains exactly one function with the same name as the file. Private functions are also `Verb-Noun`.
- A class file contains only classes and enums, is PascalCase and named after one of its classes.
- Functions do not output `PSCustomObject`, `PSObject` or `Object`. Define a class in `Private/Classes` and use it in `[OutputType()]`.
- Order in a function file: help, then `#Requires`, then the function. A `#Requires` directly above the help hides the help.
- No `Import-Module`. A dependency on another module is defined with `#Requires -Modules <name>`, the build turns it into
  `RequiredModules` in the manifest.
- Every function, public and private, has the preference block in its `begin` block, so the preferences of the caller are
  respected:

  ```powershell
  @('Confirm', 'WhatIf', 'Verbose', 'Debug', 'Information').ForEach{
    $variableName = "$($_)Preference"
    if (-not $PSBoundParameters.ContainsKey($_)) {
      $variableArgs = @{
        Confirm = $false
        Force   = $true
        Name    = $variableName
        Value   = $PSCmdlet.SessionState.PSVariable.GetValue($variableName)
        WhatIf  = $false
      }

      Set-Variable @variableArgs
    }
  }
  ```

Not enforced, but required:

- No version number anywhere, the build generates it from `majorVersion`.

## Rules the validation enforces

Structure

- Every function, and every script with parameters, has `[CmdletBinding()]`, `[OutputType()]`, a `param` block and at least a
  `process` block. `begin`, `end` and `clean` are optional.
- Comment-based help with `.SYNOPSIS`, `.DESCRIPTION` and a `.PARAMETER` for every parameter, on every script and function.
  `#Requires` goes below the help.
- Parameters and hashtable keys in alphabetical order (`[ordered]` hashtables are exempt).
- In a module, functions do not output `PSCustomObject`; define a class so the properties are known. Scripts may.

Naming

- Files and functions: `Verb-Noun` with an approved verb (`Get-Verb`) and PascalCase. Plural nouns are fine.
- Only the first letter of an abbreviation is a capital: `Get-DscConfig`, not `Get-DSCConfig`.
- Parameters PascalCase, variables camelCase, classes and enums PascalCase, class methods PascalCase without a dash.
- Splatting hashtables are named `$<name>Args`, like `$newUserArgs`.
- Folders and markdown files are snake_case. Folders which start with a `.`, the content of a module and the names in
  `AllowedName` of the config are exempt.

Types and output

- Full .NET type names: `[System.String]`, `[System.Management.Automation.SwitchParameter]`. `[PSCustomObject]`, `[ordered]`
  and `[ref]` are the exceptions.
- Every parameter has a type.
- Every `[ValidateScript()]` has an `ErrorMessage`, because the default error only shows the script block:
  `[ValidateScript({ Test-Path -Path $_ -PathType Leaf }, ErrorMessage = '[{0}] is not an existing file')]`.
- Discard output with `> $null`, not `| Out-Null` or `[void]`.
- No `Write-Host` (use `Write-Information`) and no `Format-*`.
- No `throw`: write a terminating error with `Write-Error -Message '...' -ErrorAction Stop`. Pester test files are exempt.
- Every variable in a message is within brackets: `"The file [$($path)] is missing"`. Checked for the double quoted strings
  passed to `Write-Error`, `Write-Warning`, `Write-Verbose`, `Write-Debug`, `Write-Information`, `ShouldProcess` and
  `ShouldContinue`. A message built in a variable first is not checked, but follows the same rule.

Layout

- OTBS braces, two spaces, no tabs, UTF-8 without BOM, single quotes for constant strings, no semicolons.
- No backticks for line continuation.
- Lines up to 350 characters are allowed, but not one-liners:
  - more than 4 named parameters on a command, or a command over 150 characters with more than 2: use splatting;
  - more than 3 pipeline elements, or a pipeline over 150 characters, on one line: break after the pipe;
  - one statement per line.
- Comments on their own line, with a space after the `#`.
- An empty line after the closing brace of a multi-line block, unless the next line closes another block or a region.
  Hashtables are not checked.
- Regions are written as `#region: <name>` and closed with `#endregion: <name>`, with the same name.

## Guidelines the validation cannot check

- A comment describes what something is for, not the name it has in this environment. Do not explain how the platform normally
  works.
- No hardcoded values that belong in a parameter.
- Use regions for the logical areas of a larger file.
- Validate input with parameter validation attributes instead of code in the body.
- An error message does not name a cause the script is not sure of. Show the original error instead.
- Code must add value; do not automate for the sake of automating.
