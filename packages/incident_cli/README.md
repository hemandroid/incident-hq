# incident_cli

Sets up your own incident server: it asks for your AI model, Jira and Slack
settings, checks each one live, and writes a small server project you can run
or deploy. Later it bundles each release's symbols into that project and sends a
test crash through it.

## Install

The package is not on pub.dev. Install it from the GitHub repository:

```bash
dart pub global activate --source git https://github.com/hemandroid/incident-hq.git --git-path packages/incident_cli
```

Make sure the pub cache `bin` folder is on your `PATH`. Without installing, run
`dart run bin/incident.dart <command>` from `packages/incident_cli`.

## Quick start

```bash
incident create my_server --ui     # setup in a browser on 127.0.0.1
incident create my_server          # or answer the same questions in the terminal
```

The terminal wizard has six steps: project, AI model, Jira, Slack, deploy
target and test crash. Each service step is checked against the real service
before the next one starts, so a wrong key stops you here and not at your first
production crash. After the deploy target step, the wizard writes `my_server/`
and prints the `IncidentSDK.init(...)` snippet with your app token. The last
step offers to send a test crash.

Run the server:

```bash
cd my_server
incident engine fetch
incident run
```

The server engine ships compiled and is not part of the generated project.
`incident engine fetch` downloads the engine for this machine from this
repository's release and checks it against the release's `SHA256SUMS` file.
`incident run` starts it with the project's `config.yaml` and `.env`. Binaries
exist for macOS arm64 and Linux (x64, arm64). To deploy, build the project's
`Dockerfile`, which starts from the published server image
(`linux/amd64`, `linux/arm64`), or use the Render blueprint.

To run an engine binary you built yourself, set `INCIDENT_ENGINE_BINARY` to its
path. `incident run`, `incident test-crash` and the setup page's test crash then
use that binary.

`my_server/.env` holds your keys (mode 600) and is git-ignored. The project also
holds `config.yaml`, `.env.example`, the `Dockerfile`, `render.yaml` (Render
only), a `README.md` and `releases/`. The comments in `config.yaml` and the
project's `README.md` list every server setting.

## What each step needs

| Step | You need | Where to get it |
|---|---|---|
| AI model | A provider, a model name and an API key | See the presets below |
| Jira | Site (`acme.atlassian.net`), account email, API token, project key | The token: <https://id.atlassian.com/manage-profile/security/api-tokens>. Create a token with scopes and grant `write:jira-work`, plus `read:jira-user` if you turn on automatic assignment. The project key is the prefix of your ticket ids (`ACME-12`). |
| Slack | A bot token (`xoxb-...`) and a channel id (`C0123456789`) | Create a Slack app, add the `chat:write` scope, and optionally `channels:read` so setup can confirm the bot is in the channel. Install it to your workspace, then `/invite` the bot to the channel. The channel id is at the bottom of the channel's details. |

AI presets (any OpenAI-compatible chat-completions endpoint works):

| Preset | Endpoint | Key |
|---|---|---|
| `openai` | `api.openai.com/v1/chat/completions` | required |
| `groq` | `api.groq.com/openai/v1/chat/completions` | required |
| `anthropic` | `api.anthropic.com/v1/chat/completions` | required |
| `github` | `models.github.ai/inference/chat/completions` | required |
| `ollama` | `localhost:11434/v1/chat/completions` | none |
| `custom` | the URL you give | required |
| `none` | no model | none: tickets carry a prompt to analyse by hand |

## Releasing an app

A release stack trace is unreadable until it is decoded with the debug info of
the exact build that crashed. Build with the commit baked in, then file the
symbols and source under that commit:

```bash
flutter build apk --release --obfuscate --split-debug-info=build/symbols --dart-define=COMMIT_SHA=$(git rev-parse HEAD)
incident bundle-symbols --app . --symbols build/symbols --server ../my_server
```

To assign each ticket to the developer who last changed the crashing line, add
`--blame`. It needs a git checkout that holds the release commit:

```bash
incident bundle-symbols --app . --symbols build/symbols --server ../my_server --blame
```

This also writes `releases/<sha>/blame/`, the author email of each source line at
that commit, and copies your CODEOWNERS file. The server uses these files to
assign the ticket. Commits listed in `.git-blame-ignore-revs` are skipped. The
files hold the same author emails as your git history, so keep `releases/` as
private as your source.

For a native Android app pass the R8 mapping and source roots instead:

```bash
incident bundle-symbols --app . --android-mapping app/build/outputs/mapping/release/mapping.txt \
  --android-source app/src/main --server ../my_server
```

For C and C++ pass the folder holding the binaries (ELF, Mach-O, and the
`.dSYM` DWARF files inside it); each one goes through `dump_syms`
(`cargo install dump_syms --locked`, or `--dump-syms <path>`):

```bash
incident bundle-symbols --app . --native build --server ../my_server
```

This writes Breakpad `.sym` files to `releases/<sha>/symbols/<name>/<id>/`.

This copies into `my_server/releases/<sha>/`. The server reads that folder at
startup, so redeploy after every release. `--sha` overrides the commit read
from git; it must be 7 to 40 hex characters.

## Check and test

```bash
incident check --dir my_server       # re-run the AI, Jira and Slack checks, e.g. after rotating a key
incident test-crash --dir my_server  # run a sample crash through the pipeline on this machine
incident test-crash --dir my_server --url https://my-server.example.com/ingest   # through the deployed server
```

A good local run prints the new Jira ticket's URL. A second run reports the
same bug and adds a comment instead of filing again.

## Troubleshooting

Every message below is printed by `incident check`, by the wizard or by
`incident test-crash`. Messages the server prints at startup are listed
after the table.

| Message | Fix |
|---|---|
| `AI endpoint not set.` | Choose `custom` and give a URL, or pick a preset. |
| `AI endpoint <url> is not an http(s) URL.` | Give the full URL including `https://`. |
| `AI key rejected (HTTP 401/403).` | Create a new key at the provider and check it has access to the model. |
| `Model "<name>" or endpoint not found (HTTP 404).` | Check the model name against the provider's list, and the endpoint path. |
| `AI endpoint returned HTTP <code>.` | The provider is failing or rate limiting. Retry; see its status page. |
| `Jira site <host> not found.` | Use the host only, such as `acme.atlassian.net`, without `https://`. |
| `Jira email or API token rejected.` | Use the email of the account that owns the token; create a new token. |
| `Project <KEY> not found, or this account cannot see it.` | Check the key's spelling and that the account can open the project. |
| `Project <KEY> has no "<type>" issue type.` | Use an issue type that project has, such as `Bug` or `Task`. |
| `Jira returned HTTP <code>.` | Retry; if it persists, check Atlassian's status page. |
| `Slack bot token rejected.` | Use the Bot User OAuth token (`xoxb-...`) of the installed app. |
| `Invite the bot to the channel: /invite @<bot>` | Run that command in the Slack channel. |
| `Channel <id> not found.` | Use the channel id (starts with `C`), not its name. |
| `Token works. Add the channels:read scope ...` | Not an error. Add the scope and reinstall the app if you want setup to confirm membership. |
| `Slack ... failed: <code>.` | Look the code up in Slack's API error list. |
| `Cannot reach <host>.` | Check your network, proxy or VPN. |
| `<host> sent an answer setup could not read.` | The address is not the real service; check the host or endpoint. |
| `Run the Jira check first: the Jira cloud id is missing.` | Complete the Jira step before the project is written. |
| `<dir> is not empty. Choose a new folder.` | Give `create` a folder that does not exist yet. |
| `No ticket was filed. Check the log above.` | Read the lines above it; the Jira or AI step failed after the checks passed. |
| `App token rejected.` | Use the `INGEST_APP_TOKEN` of that server, from its `.env`. |
| `Server returned HTTP <code>.` | 404: wrong ingest path. 429: rate limited, wait a minute. 413: payload too large. |
| `No .symbols files in <dir>.` | Build with `--split-debug-info=<dir>` and the same `<dir>` here. |
| `Cannot read the commit of <app>. Pass --sha.` | Run from a git checkout, or pass `--sha`. |

The engine, not the CLI, stops at startup with
`Missing required environment variable(s): ...` when a key is missing or
blank. Fill in every key it lists in the server's `.env` or `config.yaml`.

## Renaming the product

`incident` is a placeholder. Change `name` in the repository's `product.yaml`,
then run `dart run tool/rename.dart` (add `--dry-run` to preview). The CLI takes
its name from `lib/src/product.dart`, which the tool updates.
