# Changelog

All notable changes to code-validation. Add one line under Unreleased in every pull request. On a release, rename Unreleased to the
version and date, and start a new, empty Unreleased section.

Versions follow semantic versioning:

- patch (v1.0.1): a fix;
- minor (v1.1.0): something new, which works with existing setups;
- major (v2.0.0): a change which breaks existing setups, like a new rule which fails code that passed before.

## Unreleased

- The logo in the README is a plain Markdown image, so Azure DevOps does not show the HTML as text.
- A `.bicepparam` file can have parts, separated by a comment line of dashes. The parameters are in alphabetical order per part. A
  file without a divider is checked as before.

## 1.1.1 - 2026-12-27

- The messages of failed tests say what to fix: every path or line number is listed, with the expected format and an example. The
  checks themselves are the same.
- A module info file which is missing or has no valid json is reported by one failed test, and no longer by the function prefix tests
  as well.
- A PowerShell file without code, like an empty file, no longer makes the script analyzer check fail for every PowerShell file.

## 1.1.0 - 2026-12-25

- A module can set a `functionPrefix` in its json file, which the names of its functions then have to use. The switch
  `RequireFunctionPrefix` in `CodeValidationConfig.psd1` makes the prefix required for every module and is off by default.

## 1.0.0 - 2026-12-24

- First version, under the Apache-2.0 license. Copies taken before this release stay under MIT.
