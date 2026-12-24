# Changelog

All notable changes to code-validation. Add one line under Unreleased in every pull request. On a release, rename Unreleased to the
version and date, and start a new, empty Unreleased section.

Versions follow semantic versioning:

- patch (v1.0.1): a fix;
- minor (v1.1.0): something new, which works with existing setups;
- major (v2.0.0): a change which breaks existing setups, like a new rule which fails code that passed before.

## Unreleased

- New rule `Measure-ValidateScriptMessage`: every `[ValidateScript()]` needs an `ErrorMessage`. Code without one now fails.
- The code validation pipeline sets its agent pool in a job, because Azure DevOps does not accept the parameters outside a job.
- The code validation pipeline also works for a pull request of which the repository url contains a user name.
- The README explains that 'Protect access to repositories in YAML pipelines' in the organization settings wins over the project.
- The license is now Apache-2.0 instead of MIT, with a `NOTICE` file and copyright lines in the scripts. Copies taken before
  this change stay under MIT.
- New guidelines for comments, for error messages in PowerShell and for a variables file in a pipeline.
- The README explains step by step how to set up and test the pull request gate in Azure DevOps.

## 1.0.1 - 2026-12-21

- The README shows the Shim-Q logo. The repository is a template, so it can be copied to your own organization.
- The shared GitHub workflow names no organization, so it works unchanged in a copy of code-validation. It uses the rules of
  the code-validation repository of the same owner as the calling repository, or the one in `code-validation-repository`.

## 1.0.0 - 2026-12-21

- First version.
