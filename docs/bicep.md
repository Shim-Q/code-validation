# Bicep guidelines

The rules for every `.bicep` and `.bicepparam` file. The linter rules are configured in `bicep/bicepconfig.json`, the custom rules
are in `bicep/BicepRules.psm1`.

## Rules the validation enforces

Linter

- Every finding of the Bicep linter fails the validation, also a warning. The linter reports the errors of the compiler as well.
- The linter rule `use-recent-module-versions` is off. From the command line it reports that the list of versions is not
  downloaded yet, so it fails without a reason. Check for a newer version of a module by hand.
- The `bicepconfig.json` in effect is equal to `bicep/bicepconfig.json` of the code validation. Bicep uses the first
  `bicepconfig.json` in the folder of a file or in a folder above it, so the file is copied to the folder which holds the
  repositories. Do not change the copy; change the one in the code validation and copy it again.

Custom rules

- A file which deploys a resource or module has an explicit `targetScope`, also when the scope is a resource group.
- Every parameter has an `@description()`. It is shown to the person who fills in the parameter file.
- A module from a registry is referenced with an exact version, like `0.11.1`.
- A module from the public registry is an Azure Verified Module: `br/public:avm/...`.
- The parameters in a `.bicepparam` file are in alphabetical order. A divider, a comment line of only dashes like
  `// ----------`, starts a new part with its own alphabetical order. Use it to put the values somebody fills in at the top, and
  the fixed values below them.

Structure

- A folder with a `main.bicep` has a `README.md` which describes the purpose, the parameters and the outputs of the deployment.
- No tabs.

The custom rules read the text of the file. They expect a declaration (`param`, `var`, `resource`, `module`, `output`) to start
at the first position of a line, which is how the Bicep formatter writes it.

## Guidelines the validation cannot check

- A comment describes what something is for, not the name it has in this environment. Do not explain how the platform normally
  works.
- Build on Azure Verified Modules. Write a resource yourself only when there is no module for it, or when the module does not
  support what is needed.
- No values of an environment or organization in a template: names, ids, address ranges and locations are parameters. They are
  filled in in a parameter file.
- Constrain a parameter with a type and decorators (`@allowed`, `@minLength`, `@maxValue`), use a user-defined type for an
  object.
- A default value is only for a value which is the same in every environment and is not sensitive.
- A secret is a `@secure()` parameter and is never an output.
- An output only exposes what the consumer of the deployment needs.
