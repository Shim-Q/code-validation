# Changelog

All notable changes to code-validation. Add one line under Unreleased in every pull request. On a release, rename Unreleased to the
version and date, and start a new, empty Unreleased section.

Versions follow semantic versioning:

- patch (v1.0.1): a fix;
- minor (v1.1.0): something new, which works with existing setups;
- major (v2.0.0): a change which breaks existing setups, like a new rule which fails code that passed before.

## Unreleased

- The code validation pipeline validates `main` by default when it is started by hand, instead of the old `dev` branch.
- First version.
