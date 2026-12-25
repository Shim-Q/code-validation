# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Configuration of the code validation

  .DESCRIPTION
    AllowedName            names of folders and markdown files which do not have to be snake_case
    ExcludeFile            file names which are not validated
    ExcludeFolder          folder names which are not validated, on any level in the project
    ExcludePath            folders, relative to the project root, which are not validated, like the output of a build
    ModulePath             folders, relative to the project root, in which every sub folder is the source of a module
    RequireFunctionPrefix  when true, a module without a functionPrefix in its module info file fails the validation
#>
@{
  AllowedName           = @(
    'CHANGELOG.md'
    'README.md'
  )
  ExcludeFile           = @()
  ExcludeFolder         = @(
    '.git'
    'out'
  )
  ExcludePath           = @(
    'modules'
  )
  ModulePath            = @(
    'src/modules_raw'
  )
  RequireFunctionPrefix = $false
}
