# incident guide

When an app crashes in production, incident turns the crash into a ready-to-work Jira ticket: the decoded stack trace, the root cause, reproduction steps, a suggested fix and acceptance criteria, with a Slack alert. A small package in your app sends each crash to a server your team runs in its own cloud, with its own Jira, Slack and AI model.

Pick your app's page. Each takes about 15 minutes from nothing to a ticket for a test crash.

| Your app | Page |
|---|---|
| Flutter | [getting-started-flutter.md](getting-started-flutter.md) |
| Native Android (Kotlin) | [getting-started-android.md](getting-started-android.md) |
| iOS / macOS (Swift) | [getting-started-apple.md](getting-started-apple.md) |
| C / C++ (macOS, Linux) | [getting-started-native.md](getting-started-native.md) |

Then:

- [configuration.md](configuration.md): every SDK setting, and where the server settings are.
- [troubleshooting.md](troubleshooting.md): what to check when no incident arrives.
- [security.md](security.md): what is captured, where it goes and what the app token is.

## Steps every page shares

### The setup page

`incident create my_server --ui` opens a setup page on `127.0.0.1`. A strip on top shows the path a crash takes (your app, server, AI model, Jira, Slack) and lights each stop as its check passes. A rail on the left lists the six steps: Project, AI model, Jira, Slack, Deploy, Test. Each step checks your values against the real service, so a wrong key stops you here. The Activity log at the bottom shows what each check did. Run `incident create my_server` without `--ui` for the same questions in the terminal. Details: [packages/incident_cli/README.md](../packages/incident_cli/README.md#quick-start).

### Running the server locally

`incident run` listens on port `8787` (unless you chose another) on all network interfaces, not only `127.0.0.1`, so the emulator and containers can reach it. To deploy instead, build the generated `Dockerfile` or use the Render blueprint. Run it locally only on a trusted network or behind a firewall: it accepts uploads from anything that can reach your machine.

### The ticket and the alert

Open your Jira project: a new ticket holds the decoded trace, root cause and suggested fix. The Slack channel has the alert with a link to it. Crash again and the server adds a comment to the same ticket instead of filing a second one.
