<#
  .SYNOPSIS
    Clones the branch of the repository to validate

  .DESCRIPTION
    Used by the code validation pipeline. Clones one branch of a repository in Azure DevOps to the target path and places the
    'bicepconfig.json' of the code validation in the folder above it, so the Bicep linter uses the rules of the code validation.

    The clone is authenticated with the access token of the pipeline, which is read from the environment variable
    SYSTEM_ACCESSTOKEN. The build service of the pipeline needs read access to the repository to validate.

  .PARAMETER RepositoryUrl
    The url of the repository to validate

  .PARAMETER SourceBranch
    The branch to validate, with or without 'refs/heads/'

  .PARAMETER TargetPath
    The folder to clone the repository to, which should not exist yet
#>
#Requires -Version 7.4
[CmdletBinding()]
[OutputType([System.Void])]
param (
  [Parameter(Mandatory)]
  [ValidatePattern('^https://', ErrorMessage = '[{0}] is not the https url of a repository')]
  [System.String] $RepositoryUrl,

  [Parameter(Mandatory)]
  [ValidateNotNullOrEmpty()]
  [System.String] $SourceBranch,

  [Parameter(Mandatory)]
  [ValidateScript({ -not (Test-Path -Path $_) }, ErrorMessage = 'The target path [{0}] already exists')]
  [System.String] $TargetPath
)

begin {
  $InformationPreference = 'Continue'
  $ErrorActionPreference = 'Stop'
}

process {
  if (-not $ENV:SYSTEM_ACCESSTOKEN) {
    Write-Error -Message 'The environment variable [SYSTEM_ACCESSTOKEN] is empty, pass the access token of the pipeline to this script' -ErrorAction Stop
  }

  $branch = $SourceBranch -replace '^refs/heads/'
  $parentPath = Split-Path -Path $TargetPath -Parent
  New-Item -Path $parentPath -ItemType Directory -Force > $null

  Write-Information -MessageData "Cloning the branch [$($branch)] of [$($RepositoryUrl)] to [$($TargetPath)]"
  $gitArgs = @(
    '-c'
    "http.extraheader=AUTHORIZATION: bearer $($ENV:SYSTEM_ACCESSTOKEN)"
    'clone'
    '--branch'
    $branch
    '--depth'
    '1'
    '--quiet'
    $RepositoryUrl
    $TargetPath
  )

  git @gitArgs

  if ($LASTEXITCODE -ne 0) {
    Write-Error -Message "The clone of the branch [$($branch)] of [$($RepositoryUrl)] failed with exit code [$($LASTEXITCODE)]" -ErrorAction Stop
  }

  # Bicep uses the first bicepconfig.json in the folder of a file or in a folder above it
  $repositoryRoot = Split-Path -Path (Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent) -Parent
  $configPath = [System.IO.Path]::Combine($repositoryRoot, 'bicep', 'bicepconfig.json')
  Copy-Item -Path $configPath -Destination $parentPath
  Write-Information -MessageData "Copied [$($configPath)] to [$($parentPath)]"
}
