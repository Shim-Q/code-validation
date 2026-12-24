# Azure Pipelines guidelines

The rules for every `.yml` and `.yaml` file in a `.pipelines` folder. The custom rules are in `pipelines/PipelineRules.psm1`.

## Rules the validation enforces

Structure

- Every pipeline has its own folder and has the name of that folder: `.pipelines/<name>/<name>.yml`.
- Templates are in a sub folder of the pipeline, like `steps` or `templates`. Scripts are in the sub folder `scripts`.
- No tabs.

Custom rules

- An inline script has at most 5 lines. A longer script is a file in the `scripts` folder, which is called by its path. That
  script is validated with the PowerShell rules and can be run outside the pipeline.
- A variable or parameter of which the name ends with `password`, `secret`, `token`, `apikey` or `connectionstring` has no
  constant value. The value is read from a key vault or a secret variable, so it starts with `$`.

The custom rules read the text of the file, the yaml is not parsed. A file which is not valid yaml is reported by Azure DevOps
when the pipeline is saved or started, not by the validation.

## Guidelines the validation cannot check

- A comment describes what something is for, not the name it has in this environment. Do not explain how the platform normally
  works.
- No values of an environment or organization in a pipeline: the agent pool, the service connection and the names of resources
  are parameters, or come from a variable group or one variables file.
- A pipeline which deploys is not triggered by a change in a branch other than the one it deploys from.
- Start PowerShell with `pwsh: true` and import the modules a script needs in the script, do not rely on a profile.
- Give every step a `displayName` which says what the step does.
