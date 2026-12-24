# Copyright 2026 Edwin Goedhart (Shim-Q), https://github.com/Shim-Q
# SPDX-License-Identifier: Apache-2.0

<#
  .SYNOPSIS
    Returns the root, the configuration and the files to validate

  .DESCRIPTION
    Helper of the code validation, used by the test files of every language.

    The root to validate is passed by the runner (Invoke-CodeValidation.ps1) in the environment variable CODE_VALIDATION_ROOT,
    without it the code validation repository itself is validated. When the root has its own 'CodeValidationConfig.psd1' that
    one is used, otherwise the one of the code validation repository.

    The files are the ones in the root which match the filter and are not excluded by the configuration. When the runner
    passes specific files in the environment variable CODE_VALIDATION_PATH, only those are returned.

  .PARAMETER Include
    The file name filters of the files to return, like '*.ps1'
#>
#Requires -Version 7.4
[CmdletBinding()]
[OutputType([System.Collections.Hashtable])]
param (
  [Parameter(Mandatory)]
  [ValidateNotNullOrEmpty()]
  [System.String[]] $Include
)

process {
  $root = $ENV:CODE_VALIDATION_ROOT ? $ENV:CODE_VALIDATION_ROOT : $PSScriptRoot
  $root = (Resolve-Path -Path $root).ProviderPath.TrimEnd([System.IO.Path]::DirectorySeparatorChar)

  $configPath = Join-Path -Path $root -ChildPath 'CodeValidationConfig.psd1'
  if (-not (Test-Path -Path $configPath -PathType Leaf)) {
    $configPath = Join-Path -Path $PSScriptRoot -ChildPath 'CodeValidationConfig.psd1'
  }

  $config = Import-PowerShellDataFile -Path $configPath

  # use Force, otherwise the folders starting with a '.' are not scanned
  $fileArgs = @{
    File    = $true
    Force   = $true
    Include = $Include
    Path    = $root
    Recurse = $true
  }

  $files = @(Get-ChildItem @fileArgs).Where{
    $relativePath = [System.IO.Path]::GetRelativePath($root, $_.FullName) -replace '\\', '/'
    $folders = @(Split-Path -Path $relativePath -Parent) -split '[\\/]'
    $isExcludedPath = [System.Boolean] @($config.ExcludePath).Where{ $_ -and $relativePath.StartsWith("$($_)/") }

    ($_.Name -notin $config.ExcludeFile) -and (-not $folders.Where{ $_ -in $config.ExcludeFolder }) -and (-not $isExcludedPath)
  }

  if ($ENV:CODE_VALIDATION_PATH) {
    $selectedFiles = $ENV:CODE_VALIDATION_PATH -split [System.IO.Path]::PathSeparator
    $files = $files.Where{ $_.FullName -in $selectedFiles }
  }

  @{
    Config     = $config
    Files      = @($files)
    IsSelected = [System.Boolean] $ENV:CODE_VALIDATION_PATH
    Root       = $root
  }
}
