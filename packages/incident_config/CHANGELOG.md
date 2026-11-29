# Changelog

## Unreleased

- New optional server settings `JIRA_AUTO_ASSIGN`, `JIRA_TEAM_LEAD_ACCOUNT_ID` and `JIRA_OWNER_MAP`.
- New optional `REGRESSION_DETECTION` (`on` or `off`, default `off`) and `JIRA_REGRESSION_LINK_TYPE` (default `Relates`) settings.
- Public repository: this package stays open source and is the configuration contract that the CLI and the compiled server engine share.

## 1.0.0

- First release. Moves the configuration schema, the environment loader, the
  private-file helper, the constant-time token comparison and the commit SHA
  pattern into one package that the CLI and the server share.
