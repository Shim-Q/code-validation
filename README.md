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

One pipeline validates the pull requests of every repository. Those repositories do not need a pipeline file of their own.

1. **Create the pipeline.** Pipelines > New pipeline > Azure Repos Git > `code-validation` > Existing Azure Pipelines YAML file,
   with the path `/.pipelines/code-validation/code-validation.yml`. Choose **Save** in the menu next to Run. A run by hand needs
   the url of a repository, so running it now without one fails.
2. **Give it read access.** In Project settings > Repositories > the repository > Security, the build service of the project
   (`<project> Build Service (<organization>)`) needs **Read** set to Allow, for every repository to validate.
3. **Check 'Protect access to repositories in YAML pipelines'**, in Project settings > Pipelines > Settings. When it is on, the
   access token of the pipeline cannot read a repository which is not in the yaml. Turn it off for this project, or reference the
   repositories in the yaml. The same setting exists in Organization settings > Pipelines > Settings. When it is on there, it
   wins and cannot be turned off in the project, so turn it off in the organization first. With the setting off, a pipeline can
   read every repository its build service has access to, so give that account no more access than it needs.
4. **Make the check required.** In Project settings > Repositories > the repository > Policies > `main`, add a **Build
   Validation** with this pipeline, trigger **Automatic** and policy requirement **Required**. Leave the path filter empty. Repeat
   this for every repository to validate.
5. **Test it.** Open a pull request with a deliberate mistake, like a script with `Write-Host`. The check has to fail and block
   the pull request. Remove the mistake, and the check has to pass.

The pipeline clones the source branch of the pull request and validates it. The agent pool is a parameter of the pipeline. The
agent needs git, PowerShell 7.4 and the Bicep CLI; the PowerShell modules are installed from the PowerShell Gallery when they
are missing.

This setup is tested with a Microsoft-hosted agent and with all repositories in one project. A self-hosted agent pool, a
repository in another project and a pull request from a fork are not tested.

### When the pipeline fails

The **Tests** tab of the run shows what to fix for every failed test. The tab only shows failed tests by default, so it looks empty
when everything passed. Clear the filter on **Outcome** to see the passed tests.

| Message or symptom | What to check |
| --- | --- |
| The clone of the branch failed | The read access of step 2 and the setting of step 3, also in the organization |
| `Detected characters in arguments` | The setting 'Enable shell tasks arguments validation' refuses characters like `@` in the arguments of a script. Pass the value as an environment variable under `env`, like the pipeline does with the url |
| The Bicep CLI is not found | Install it on the agent |

## A configuration for one repository

`CodeValidationConfig.psd1` holds the excluded files and folders, the excluded paths from the root (like the build output
`modules`), the module folders and the names which do not have to be snake_case. A repository can have its own copy of this file in its root, which then replaces the one of the code validation.

Set `RequireFunctionPrefix` to `$true` when every module needs a `functionPrefix`, see `docs/powershell.md`. It is off by default.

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
