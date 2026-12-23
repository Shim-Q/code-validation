<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Shim-Q/.github/main/profile/logo-dark.svg">
  <img alt="Shim-Q" src="https://raw.githubusercontent.com/Shim-Q/.github/main/profile/logo-light.svg" width="200">
</picture>

# Code validation

The single source of the coding guidelines for PowerShell, Bicep and Azure Pipelines, and the validation which enforces them.
A repository which is validated does not contain any validation code.

| Folder | Content |
| --- | --- |
| `docs` | The guidelines in words: `powershell.md`, `bicep.md`, `azure_pipelines.md` |
| `powershell` | PSScriptAnalyzer settings, the custom rules and their samples |
| `bicep` | `bicepconfig.json` for the linter, the custom rules and their samples |
| `pipelines` | The custom rules for pipelines and their samples |
| `.pipelines/code-validation` | The pipeline which validates another repository, used as pull request gate in Azure DevOps |
| `.github/workflows` | The workflow which runs the validation on GitHub, also for other repositories |

## Requirements

PowerShell 7.4 or later, Pester 6, PSScriptAnalyzer 1.24 or later and the Bicep CLI.

## Use it on your own machine

Clone this repository next to the repositories to validate, with the folder name `code-validation`:

```text
<folder>/
  bicepconfig.json     copy of code-validation/bicep/bicepconfig.json
  code-validation/
  <repository>/
```

Validate a repository, or one or more files in it:

```powershell
./code-validation/Invoke-CodeValidation.ps1 -ValidationPath ./my-repository
./code-validation/Invoke-CodeValidation.ps1 -ValidationPath ./my-repository -Path ./my-repository/src/scripts/Get-Something.ps1
```

Copy `bicep/bicepconfig.json` to the folder which holds the repositories. Bicep uses the first `bicepconfig.json` in the folder
of a file or in a folder above it; it cannot be pointed at a file in another repository. The validation fails when the copy
differs.

### VS Code

Add this to `.vscode/settings.json` of a repository, so the editor shows the findings of the same PowerShell rules:

```json
{
  "powershell.scriptAnalysis.enable": true,
  "powershell.scriptAnalysis.settingsPath": "../code-validation/powershell/PSScriptAnalyzerSettings.psd1"
}
```

The settings file loads the custom rules with the path `../code-validation/powershell/ScriptAnalyzerRules.psm1`, relative to
the folder the PowerShell extension works from. That is the repository which is opened in VS Code. When the folder which holds
the repositories is opened instead, set `powershell.cwd` to one of the repositories.

## Use it on GitHub

`.github/workflows/code-validation.yml` runs the validation on GitHub Actions. In this repository it runs on every pull request
to `main`. Another repository on GitHub calls it with a small workflow of its own, in `.github/workflows/code-validation.yml`:

```yaml
name: code-validation

on:
  pull_request:
    branches:
      - main

permissions:
  contents: read

jobs:
  validate:
    uses: Shim-Q/code-validation/.github/workflows/code-validation.yml@main
```

- `validation-path` (under `with:`) validates only a folder of the repository, for example `.vscode/workspace_tools`.
- `code-validation-ref` uses the rules of another branch or tag of code-validation, for example `v1.0.0`. The default is `main`.
- `code-validation-repository` uses the rules of another code-validation repository, as `owner/name`. The default is the
  `code-validation` repository of the same owner as the calling repository.

In a copy of code-validation in your own organization, the shared workflow works without changes. Only the `uses` line in the
calling repositories names `Shim-Q`; replace it with your own organization. The run reads code-validation with its own token,
which can only read a public repository or the repository of the run itself. Keep your copy of code-validation public, or add a
token with read access to the checkout step.

The check is called `validate / validate` in the calling repository and `validate` in this one. Make it a required status check
in the branch protection of `main`, so a pull request can only be merged when the validation passes. The runner installs
Pester and PSScriptAnalyzer from the PowerShell Gallery, and the Bicep CLI when it is missing.

## Use it as pull request gate in Azure DevOps

1. Create a pipeline from `.pipelines/code-validation/code-validation.yml` in this repository.
2. Add that pipeline as build validation in the branch policy of the branch to protect, for every repository to validate.
3. Give the build service of the project read access to those repositories. With the project setting 'Protect access to
   repositories in YAML pipelines' turned on, the access token of the pipeline cannot read a repository which is not in the
   yaml; turn the setting off for this pipeline's project or reference the repositories in the yaml. The same setting exists in
   the organization settings (Pipelines > Settings). When it is on there, it wins and cannot be turned off in the project, so
   turn it off in the organization first.

The pipeline clones the source branch of the pull request and validates it. The agent pool is a parameter of the pipeline. The
agent needs git, PowerShell 7.4 and the Bicep CLI; the PowerShell modules are installed from the PowerShell Gallery when they
are missing.

## A configuration for one repository

`CodeValidationConfig.psd1` holds the excluded files and folders, the excluded paths from the root (like the build output
`modules`), the module folders and the names which do not have to be snake_case. A repository can have its own copy of this file in its root, which then replaces the one of the code validation.

## Change a rule

Every custom rule is a `Measure-*` function with a `<rule>.bad.txt` and a `<rule>.good.txt` in the `rule_samples` folder of its
language. The validation of this repository fails when a rule has no samples, when the bad sample is not reported or when the
good sample is:

```powershell
./Invoke-CodeValidation.ps1
```

## License

Licensed under the [Apache License 2.0](LICENSE). You may use, change and sell the code. When you pass it on outside your
organization, for example to a client, include `LICENSE` and `NOTICE`, keep the copyright lines in the scripts and state in
every file you changed that you changed it.
