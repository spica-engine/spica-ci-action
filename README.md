# Spica CI action

Runs `spica plan` or `spica apply` in GitHub Actions and reports the result as a pull request comment, a commit status and a job summary.

Linux and macOS runners. It is a composite action, so it needs `bash`, `node` and `npm` on the runner (all present on GitHub-hosted runners).

## Usage

Plan on pull requests:

```yaml
on:
  pull_request:

permissions:
  contents: read
  pull-requests: write
  statuses: write

jobs:
  plan:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 24
      - uses: spica-engine/spica-ci-action@v1.1.0
        env:
          SPICA_URL: ${{ secrets.SPICA_URL }}
          SPICA_APIKEY: ${{ secrets.SPICA_PLAN_APIKEY }}
        with:
          command: plan
```

Apply after a merge. Pin the action to a commit SHA here, because this job holds a key that can change your instance. A SHA, like a version tag, cannot be moved:

```yaml
on:
  push:
    branches: [main]

permissions:
  contents: read
  statuses: write

concurrency:
  group: spica-apply
  cancel-in-progress: false

jobs:
  apply:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: 24
      - uses: spica-engine/spica-ci-action@<commit sha>
        env:
          SPICA_URL: ${{ secrets.SPICA_URL }}
          SPICA_APIKEY: ${{ secrets.SPICA_APPLY_APIKEY }}
        with:
          command: apply
```

## Versions

Releases are exact versions such as `v1.0.0`. There is no moving `v1` tag, so what you pin is what runs. Version tags are locked: they cannot be moved or deleted. To get new versions, let Dependabot update the `uses:` line:

```yaml
# .github/dependabot.yml
version: 2
updates:
  - package-ecosystem: github-actions
    directory: /
    schedule:
      interval: weekly
```

## Inputs

| Input         | Default            | Description                                                                                         |
| ------------- | ------------------ | --------------------------------------------------------------------------------------------------- |
| `command`     | required           | `plan` or `apply`.                                                                                  |
| `cli-version` | `0.25.1`           | Version of `@spica/cli` to install. The default is the version this action is tested with, installed from the lockfile in `cli/`. Any other version resolves its dependencies at install time. Needs 0.23.2 or later. |
| `path`        | working directory  | Folder that holds the Spica resources, for example in a monorepo. |
| `skip-secret-values` | `false` | `plan` only: secret values are neither required nor compared, so a changed value doesn't show. `apply` ignores it. Needs `cli-version` 0.25.1 or later. |
| `concurrency` | the CLI's        | Maximum parallel API requests.                                                                      |
| `abort-on-error` | `true`        | `apply` only: stop at the first failure. With `false` the CLI applies the rest, retries what failed, and the step still fails if anything is left. |
| `comment`     | `true`             | Create or update one comment on the pull request. Ignored outside `pull_request` events.            |
| `status-name` | `spica/<command>[/<path>]` | Commit status context. Set it to an empty string to disable statuses.                               |
| `github-token`| `github.token`     | Token for comments and statuses.                                                                    |

## Connection

The action connects with two environment variables, the same names the CLI uses. Set them with `env:` on the step or the job:

| Variable       | Description                                        |
| -------------- | -------------------------------------------------- |
| `SPICA_URL`    | Spica API URL, for example `https://example.com/api`. |
| `SPICA_APIKEY` | API key. Use a read-only key for `plan`.              |

Set them on the action's step, not on the job, so other steps and the actions they run never see the key.

## Outputs

| Output        | Description                                       |
| ------------- | ------------------------------------------------- |
| `totals`      | Planned changes as `+creates ~updates -deletes`.  |
| `has-changes` | `true` when the plan has changes, else `false`.   |
| `creates`, `updates`, `deletes` | The three counts.               |

For `apply`, the outputs describe the plan that was applied.

## What it does

- Installs the pinned CLI into a temporary directory, never globally. No package may run its install scripts, and npm does not see the job's environment: it gets `PATH`, `HOME`, `TMPDIR`, proxy and certificate settings, `npm_config_*` and `NODE_AUTH_TOKEN`.
- Creates the context (`spica context set` and `switch`) in a temporary `HOME` that only the spica commands see. Jobs on the same machine cannot see each other's context. The directory is removed when the job ends, also after a failure or a cancellation. The API key reaches `spica context set` through the `SPICA_APIKEY` environment variable, so it never appears in a process list. No later CLI command gets it, and none gets the GitHub token.
- Passes your `SPICA_VALUE_*` variables through, so set them with `env:` on the step or the job:

  ```yaml
  - uses: spica-engine/spica-ci-action@v1.1.0
    env:
      SPICA_VALUE_STRIPE_KEY: ${{ secrets.STRIPE_KEY }}
    with: ...
  ```
- Writes the full report to the job summary. The comment holds the same report cut to fit GitHub's comment size limit, with a note when it was cut. A failed run still gets a summary, a comment and a failure status.
- Marks the status `pending` first, then `success` or `failure`. The comment is found by a hidden marker that contains the status name, so plan and apply do not overwrite each other.

The report is the CLI's own `--format markdown` output, posted as is. The action only adds a hidden marker, and cuts it at a line boundary, closing any open code block, when it is too long for a comment.

## Permissions

| Permission              | Needed for                         |
| ----------------------- | ---------------------------------- |
| `contents: read`        | `actions/checkout`.                |
| `pull-requests: write`  | The pull request comment.          |
| `statuses: write`       | Commit statuses.                   |

A failing comment or status call only logs a warning. It never hides the plan or apply result.

## Pull requests from forks and Dependabot

GitHub gives fork pull requests no secrets and a read-only token. Dependabot pull requests get a read-only token and their own secret store, called Dependabot secrets, instead of the repository's Actions secrets.

When `SPICA_URL` or `SPICA_APIKEY` is empty on such a pull request, the action skips with a notice and a summary line and succeeds. To run on Dependabot pull requests, add the same secrets under Dependabot secrets. The plan then runs normally. The read-only token cannot write the comment or the commit status, which only logs a warning, and the job summary still has the full report. Do not use `pull_request_target` to get around this: it would run your plan with secrets against code the pull request author controls.

## Limits

- A `.spicarc*` file in the working directory makes the action fail, because `spica context switch` would rewrite it.
- The API key is passed to `spica context set` on its command line, so another user on the same host can see it in the process list for a moment. Use dedicated runners if that matters.
- Windows runners are not supported.

## Changing the default CLI version

Update `cli-version` in `action.yml`, then the lockfile. The tests fail when they differ.

```sh
cd cli
npm install --package-lock-only --ignore-scripts --save-exact @spica/cli@<version>
```
