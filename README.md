<p align="center">
  <img src="assets/icon.png" width="160" height="160" alt="NixBot Effects logo" />
</p>

<h1 align="center">nixbot-effects</h1>

<h4 align="center">
  Declare <a href="https://github.com/Mic92/nixbot">NixBot</a> jobs in
  <a href="https://flake.parts/">flake-parts</a> with GitHub Actions-style triggers.
</h4>

<p align="center">
  <a href="#quick-start">Quick start</a> •
  <a href="#jobs">Jobs</a> •
  <a href="#triggers">Triggers</a> •
  <a href="#effects">Effects</a> •
  <a href="#shell-helpers">Shell helpers</a> •
  <a href="#development">Development</a> •
  <a href="#license">License</a>
</p>

## Quick start

In a Git repository on `x86_64-linux`, save this as `flake.nix` to try the
`greet` job locally. To run it automatically on push,
[set up a NixBot server](https://github.com/Mic92/nixbot#getting-started)
to build your repository.

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";
    nixbot-effects.url = "github:zakuciael/nixbot-effects";
  };

  outputs = inputs@{ flake-parts, nixbot-effects, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "x86_64-linux" ];
      imports = [ nixbot-effects.flakeModule ];

      nixbot-effects = { effects, pkgs, ... }: {
        jobs.greet = {
          on.push = true;
          effect = effects.mkEffect {
            inputs = [ pkgs.hello ];
            effectScript = "hello";
          };
        };
      };
    };
}
```

Lock the inputs and commit both files. The
[NixBot CLI](https://github.com/Mic92/nixbot/blob/main/docs/CLI.md#effects)
reads them from `HEAD`.

```shell
git add flake.nix
nix flake lock
git add flake.lock
git commit -m "feat: add greet effect"
nix run github:Mic92/nixbot#nixbot-cli -- effects run greet.default
```

The job prints `Hello, world!`.

## Jobs

Each job pairs one `effect` with one trigger (`on`). Local runs execute
the effect's script, including any external writes it makes.

Set `defaultEffectSystem` at the top level of the flake-parts configuration.
It defaults to `"x86_64-linux"`. Set it to `"aarch64-linux"` for an ARM Linux runner.

Define jobs inline as in the [quick start](#quick-start) or set
`nixbot-effects = ./effects.nix;` and put the job examples in `effects.nix`.

```nix
{ config, effects, pkgs, ... }:
{
  # Add jobs here.
}
```

### Module arguments

| Argument           | Available values                                                                                      |
| ------------------ | ----------------------------------------------------------------------------------------------------- |
| `effects`          | [Effect constructors and SSH helper](#effects)                                                        |
| `config`           | The resolved effects configuration, including `config.jobs` and [`config.repo`](#repository-metadata) |
| `system`, `pkgs`   | The selected system and its Nixpkgs packages                                                          |
| `inputs'`, `self'` | Input and project outputs for that system, such as `self'.packages.default`                           |
| `config'`          | The flake-parts `perSystem` configuration for that system                                             |
| `lib`              | Nixpkgs library functions                                                                             |

### Repository metadata

`config.repo` contains read-only information about the current checkout.
See [Branches and tags](#branches-and-tags) for a job that passes
`config.repo.ref` to an effect script.

| Checkout field | Value                                                                       |
| -------------- | --------------------------------------------------------------------------- |
| `ref`          | Full Git ref, such as `refs/heads/main` or `refs/tags/v1.0`                 |
| `branch`       | Branch name, such as `main`, or `null` when the checkout is not on a branch |
| `tag`          | Tag name, such as `v1.0`, or `null` when the checkout is not on a tag       |
| `rev`          | Full commit hash                                                            |
| `shortRev`     | Abbreviated commit hash                                                     |

The runner can also provide the following fields. Reading one that the runner
omits causes an evaluation error.

| Optional field  | Value                                         |
| --------------- | --------------------------------------------- |
| `owner`         | User or organization that owns the repository |
| `name`          | Repository name                               |
| `forgeType`     | Hosting service, such as `github` or `gitlab` |
| `remoteHttpUrl` | HTTP or HTTPS clone URL                       |
| `remoteSshUrl`  | SSH clone URL                                 |
| `webUrl`        | Repository URL for a web browser              |

### Job names and outputs

Set exactly one trigger under `on`. A `null` value omits a trigger.
`on.push = false;` counts as a trigger because it builds dependencies.
You can set several filters on one trigger.
Several jobs can [reuse the same effect](#events).

Set `namespace` to group push or event jobs in NixBot. Each job keeps its own
trigger. Both checks match `main`. Only the Git check matches release branches.

```nix
jobs = {
  hello = {
    namespace = "check";
    on.push.branches = "main";
    effect = effects.mkEffect {
      inputs = [ pkgs.hello ];
      effectScript = "hello";
    };
  };
  git = {
    namespace = "check";
    on.push.branches = [ "main" "release/*" ];
    effect = effects.mkEffect {
      inputs = [ pkgs.git ];
      effectScript = "git --version";
    };
  };
};
```

Use `nix shell github:Mic92/nixbot#nixbot-cli` to get the `nbo` command.
On `main`, run either check with `nbo effects run check.hello` or
`nbo effects run check.git`.

Several jobs can share a namespace. A job name cannot match any namespace.
In this example, adding `jobs.check` fails evaluation before the module
returns any outputs, even if `jobs.check` uses a different trigger.

The job key sets the default derivation name for `effects.mkEffect`.
An explicit `name` overrides it without changing the CLI path.
Each job key must be unique across namespaces. Use unquoted Nix identifiers
for the namespace and job key. For jobs with a namespace, NixBot reserves
the keys `_type`, `dependencies`, `effectScript`, `isEffect`,
`recurseForDerivations` and `run` for effect discovery.

| Trigger for `jobs.report` | Path under `herculesCI` without a namespace  | Path with `namespace = "check";`         |
| ------------------------- | ------------------------------------------- | -------------------------------------- |
| `on.push`                 | `onPush.report.outputs.effects.default`     | `onPush.check.outputs.effects.report`   |
| `on.schedule`             | `onSchedule.report.outputs.effects.default` | Evaluation fails                       |
| `on.comment`              | `onEvent.comment.report`                    | `onEvent.comment.check.report`          |

For a comment job with `namespace = "check";`, use
`nbo effects run --event comment --pr 7 --command report check.report`.
Without a namespace, use `report` as the last argument.

> [!NOTE]
> `nbo effects list` and `nbo effects run report.default` read `HEAD` and ignore
> uncommitted changes. With staged or unstaged changes to tracked files,
> `nbo effects list .` and `nbo effects run .#report.default` can fail with
> `malformed object name '…-dirty'`. Omit the explicit flake reference to run
> the committed version.

## Triggers

### Branches and tags

By default, NixBot runs push effects after a successful default branch build.
Other branches and pull requests normally build only their dependencies.
See [NixBot's repository settings](https://github.com/Mic92/nixbot#per-repository-configuration)
for `effects_branches` and `effects_on_pull_requests`. A filter in your flake
cannot grant permission to run on another branch.

```nix
jobs.release = {
  on.push = {
    branches = [ "main" "release/*" ];
    tags = "v[0-9]*";
  };
  effect = effects.mkEffect {
    REF = config.repo.ref;
    effectScript = ''echo "Releasing $REF"'';
  };
};
```

Both filters accept a string or list. A branch matches any `branches` pattern.
A tag matches any `tags` pattern. Setting only one filter excludes the other
kind of ref. An empty list omits the filter.

Use `*` for any sequence, including slashes, `?` for one character and
`[a-z]` or `[!a-z]` for a character class. Patterns match the entire short name.

| `on.push`                      | Result                                                                                    |
| ------------------------------ | ----------------------------------------------------------------------------------------- |
| `null` or omitted              | Omit the push job.                                                                        |
| `true` or `{ }`                | Enable the job for branches and tags.                                                     |
| `false`                        | Build only the dependencies.                                                              |
| `{ branches = "release/*"; }`  | Run on matching release branches. Build only the dependencies on other branches and tags. |
| `config.repo.branch == "main"` | Run on `main` and check dependencies elsewhere.                                           |

NixBot skips tag effects that declare `after`. Use a shared `lock` to prevent
concurrent tag runs.

### Schedules

```nix
jobs.update = {
  on.schedule = { dayOfWeek = "Mon"; hour = 6; minute = 30; };
  effect = effects.flakeUpdate { perInput = true; };
};
```

This runs every Monday at 06:30 UTC. `flakeUpdate` defaults to GitHub.
For Gitea or GitLab, set `forgeType = "gitea";` or `forgeType = "gitlab";`
inside `effects.flakeUpdate`.

Omit `namespace` on any job with `on.schedule`.
NixBot stores one set of time conditions per schedule. Combining `namespace` with `on.schedule`
fails evaluation before the module returns any jobs.

All specified schedule conditions must match.
Use `nbo effects list-schedules` to inspect the generated schedule.
Run the example locally with `nbo effects run-scheduled update default`.

| Field        | Accepted values                     | When omitted or `null`                    |
| ------------ | ----------------------------------- | ----------------------------------------- |
| `minute`     | One integer from 0 to 59            | A stable minute derived from the job name |
| `hour`       | One integer from 0 to 23 or a list  | Every hour                                |
| `dayOfWeek`  | `"Mon"` through `"Sun"` or a list   | Every day of the week                     |
| `dayOfMonth` | One calendar day or a list, 1 to 31 | Every day of the month                    |

NixBot runs schedules from the default branch. The scheduler ignores effect
`after`, `lock` and `when.changed` values. Set `hour` for a once-a-day job.

### Events

These jobs share a preview effect. One runs after a successful build
that matches the PR filters. The other responds to a `/preview` comment.

```nix
jobs = let
  effect = effects.mkEffect {
    lock = "preview-{pr}";
    effectScript = ''
      echo "Preview requested for PR $NIXBOT_PR_NUMBER" |
        nixbot-pr-comment --replace-marker preview
    '';
  };
in {
  preview = {
    on.build_finished = {
      labels = "preview";
      modified = [ "src/*" "flake.lock" ];
      status = "succeeded";
    };
    inherit effect;
  };
  preview-command = {
    on.comment = { commands = "preview"; permission = "write"; };
    inherit effect;
  };
};
```

Each trigger has its own conditions. Use `true` to match all deliveries of
that kind and `null` to omit the trigger. Put conditions on the trigger itself.
The module generates `when` from those conditions. Event jobs reject `after`
and a nonempty `mkEffect.when`.

| Event                 | When NixBot delivers it                                                    |
| --------------------- | -------------------------------------------------------------------------- |
| `pull_request`        | A PR head builds successfully, including checks on reopen or label changes |
| `comment`             | A PR comment starts with a slash command                                   |
| `pull_request_closed` | A PR closes or merges                                                      |
| `build_finished`      | A branch or PR build finishes, including a branch push that reused a build |

All conditions on one trigger must match. List fields also accept a single string.

| Condition    | Match rule                                                                                                       |
| ------------ | ---------------------------------------------------------------------------------------------------------------- |
| `permission` | Minimum `read`, `write` or `admin` permission of the actor or PR author. Only the commenter counts for commands. |
| `branches`   | Any glob matches the PR base branch or the built branch.                                                         |
| `status`     | The build status is one of `"succeeded"` or `"failed"`.                                                          |
| `labels`     | The PR has every listed label.                                                                                   |
| `modified`   | At least one changed PR file matches any listed glob.                                                            |
| `commands`   | The command name matches one entry without the leading slash. Only for `comment`.                                |
| `transition` | `"broke"` or `"fixed"` relative to the previous build. Only for `build_finished`.                                |

On `build_finished`, nonempty `labels` and `modified` filters require a PR.
Compare the following two deliveries. The second reports a `skipReason`.

```shell
nbo effects list --event build_finished --pr 7 --label preview --modified src/main.nix
nbo effects list --event build_finished --pr 7 --label preview --modified README.md
```

NixBot evaluates event definitions on the default branch. See
[Event effects](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#event-effects)
for the event payload, environment variables and `nixbot-pr-comment`.

> [!WARNING]
> With `checkout = true`, a PR event can provide untrusted PR code.
> The checkout has no push credentials, but the effect can still read its secrets.
> Require an appropriate `permission` before running code from that checkout.

## Effects

Use the `effects` argument inside `nixbot-effects`. To adapt an example from
[NixBot's effects guide](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md),
put the constructor call in `jobs.<name>.effect` and the trigger in
`jobs.<name>.on`. The module generates the `herculesCI` output for you.

### Supported functions

This [library](effects/default.nix) wraps the effect constructors exposed by
`nixbot.lib.effects` to add the [`writeAgeKey` and `setupGit` shell helpers](#shell-helpers).

| Function                                                                                                           | Purpose                                                                |
| ------------------------------------------------------------------------------------------------------------------ | ---------------------------------------------------------------------- |
| [`mkEffect`](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#your-first-effect)                          | Run a shell script with Nix packages and optional secrets.             |
| [`flakeUpdate`](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#updating-flakelock)                      | Update lock files and open pull requests. See [Schedules](#schedules). |
| [`runNixOS`](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#switching-a-machine-to-a-configuration)     | Deploy a NixOS configuration over SSH.                                 |
| [`runNixDarwin`](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#switching-a-machine-to-a-configuration) | Deploy a nix-darwin configuration over SSH.                            |
| [`ssh`](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#running-a-script-on-a-host)                      | Generate a shell fragment that runs a script on a remote host.         |
| [`mkCachePin`](#mkcachepin)                                                                                        | Upload outputs to niks3 and protect them from garbage collection.      |

The library exports `ssh` unchanged from NixBot. This project adds `mkCachePin`,
which inherits the shell helpers from the wrapped `mkEffect`.

If you supply a derivation from another library, the module leaves its
shell environment alone.

See NixBot's [`mkEffect` arguments](https://github.com/Mic92/nixbot/blob/main/herculesCI/effects-lib.nix)
and [scripts and phases](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#state-files-and-phases)
for the available options.

### Skip unchanged inputs

Use [`on.push`](#branches-and-tags) to select branches or tags. Set
`when.changed` on the effect to skip runs when its inputs are unchanged.
Here the job tracks the store path of `pkgs.hello` on `main`.

```nix
jobs.check-tool = {
  on.push.branches = "main";
  effect = effects.mkEffect {
    inputs = [ pkgs.hello ];
    when.changed.tool = pkgs.hello;
    effectScript = ''hello --version'';
  };
};
```

See [Skipping unchanged effects](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#skipping-unchanged-effects)
for how NixBot compares runs.

### Job dependencies

For jobs without a namespace, use the job name in `after`. Add this job alongside
`check-tool` and run `nbo effects graph` to inspect the dependency.

```nix
jobs.report = {
  on.push.branches = "main";
  effect = effects.mkEffect {
    after = [ "check-tool" ];
    lock = "reports";
    effectScript = ''echo "Tool check passed"'';
  };
};
```

The module expands `after = [ "check-tool" ];` to
`after = [ [ "check-tool" "default" ] ];`. A job name always selects `default`.
It does not wait for every effect in a namespace.

For [jobs with a namespace](#job-names-and-outputs), use `namespace.job`.
For example, `after = [ "check.hello" ];` expands to `after = [ [ "check" "hello" ] ];`.
You can mix job names, dotted names, namespace wildcards and explicit paths in the same list.
Include the namespace even when both jobs share it.

Use `after = [ "check.*" ];` to wait for every other push job in `check`.
For the [two checks above](#job-names-and-outputs), this expands to
`after = [ [ "check" "git" ] [ "check" "hello" ] ];`.
The wildcard includes dependency-only builds and skips event jobs.
Evaluation fails if the wildcard matches no other push jobs.

Make sure the dependencies run on every branch that runs the reporting job.
See NixBot's
[ordering and locks](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#ordering-effects)
for how the runner handles dependencies and concurrent runs.

### `mkCachePin`

Upload a package and its headers under separate pin names. Each pin protects
the selected output and its dependencies from garbage collection.

```nix
jobs.pin = {
  on.push.branches = "main";
  effect = effects.mkCachePin {
    serverUrl = "https://cache.example.org";
    lock = "cache";
    pins = {
      openssl = pkgs.openssl;
      openssl-headers = pkgs.openssl.dev;
    };
  };
};
```

Replace the example URL with your [niks3](https://github.com/Mic92/niks3) server.
Configure it to trust [NixBot's OIDC issuer](https://github.com/Mic92/nixbot/blob/main/docs/WORKLOAD_IDENTITY.md)
and allow this repository to write the selected pins.

| Argument           | Default            | Purpose                                                              |
| ------------------ | ------------------ | -------------------------------------------------------------------- |
| `serverUrl`        | Required           | Server URL and ID token audience.                                    |
| `pins`             | Required           | Nonempty set of pin names mapped to derivations or selected outputs. |
| `clientPackage`    | `pkgs.niks3`       | Client supporting `push --pin` and `--auth-token-script`.            |
| `name`             | `"cache-pin"`      | Derivation name.                                                     |
| `inputs`           | `[ ]` (empty list) | Extra packages alongside Nix.                                        |
| `idTokenAudiences` | `[ ]` (empty list) | Additional audiences alongside `serverUrl`.                          |

To use the upstream client, add `niks3.url = "github:Mic92/niks3";` inside
the `inputs` block of `flake.nix`. Add `inputs'` to the arguments of
`effects.nix` and set `clientPackage = inputs'.niks3.packages.default;`.

Names must match `[a-zA-Z0-9._-]{1,256}`. The names `.` and `..` are invalid.
The helper sets `effectScript` and forwards other arguments to `mkEffect`.
Each pin uses a separate push.
A failure stops the job and leaves earlier updates in place.
For event jobs, the selected outputs come from the default branch.
Filtering on a PR or branch does not change the revision NixBot evaluates.

### Using a host from your flake

Capture `self` in the outer flake-parts module to access a host configuration
inside a job. Import this example alongside `nixbot-effects.flakeModule`.
Replace `web` and the SSH destination with your host. The `deploy-key` secret
must contain the private key and a verified `knownHosts` entry.

```nix
{ self, ... }:
{
  nixbot-effects = { effects, ... }: {
    jobs.deploy = {
      on.push.branches = "main";
      effect = effects.runNixOS {
        configuration = self.nixosConfigurations.web;
        ssh.destination = "root@web.example.org";
        secretsMap.ssh = "deploy-key";
        userSetupScript = ''
          writeSSHKey
          readSecretString ssh .knownHosts > ~/.ssh/known_hosts
        '';
        lock = "web";
      };
    };
  };
}
```

For macOS, use `effects.runNixDarwin` with `self.darwinConfigurations.<host>`.

## Shell helpers

The [custom setup hook](effects/scripts/effects-custom-funcs.sh) adds two
functions to the [effect constructors](#supported-functions).

| Function                      | Behavior                                                                                                                                            |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| `writeAgeKey [secret] [file]` | Write `.privateKey` from `age` to `~/.config/sops/age/keys.txt` by default.                                                                         |
| `setupGit [secret]`           | Set the Git author from `git-author` by default. Mark all directories as safe in the sandbox's global Git config. Include `pkgs.git` in the effect. |

### Supply secrets

Map each name used in the script to a secret configured on the runner.
The following job reads `data.privateKey` from `deploy-key` and
`data.username` and `data.email` from `bot-identity`.

```nix
jobs.identity = {
  on.push.branches = "main";
  effect = effects.mkEffect {
    inputs = [ pkgs.git ];
    secretsMap = {
      age = "deploy-key";
      git-author = "bot-identity";
    };
    userSetupScript = ''
      writeAgeKey
      setupGit
    '';
    effectScript = ''
      test -s "$HOME/.config/sops/age/keys.txt"
      git config --get user.name
    '';
  };
};
```

For local tests, pass a file outside the repository with
`nbo effects run --secrets /path/to/secrets.json identity.default`.
Keep credentials out of derivation attributes, scripts and logs.

See NixBot's guides to [local secrets](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#running-locally-with-secrets),
[reading secrets](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#reading-secrets)
and [writing credentials](https://github.com/Mic92/nixbot/blob/main/docs/EFFECTS.md#writing-credentials)
for the secret format and built-in shell helpers.

## Development

Run the unit tests on your system and evaluate the checks for all supported
systems from the repository root.

```shell
nix flake check
nix flake check --all-systems --no-build
```

Each test suite is a flake-parts module. Register new suites in
[`tests/default.nix`](tests/default.nix). The unit tests cover pattern matching,
trigger handling, generated outputs and cache pins.

Run `nix flake update nixbot` to update the upstream effects library.
Check the [constructor wrappers](effects/default.nix) when upstream adds a new
constructor. Keep `runIf` internal to the flake module.

## License

Distributed under the MIT license. See the [LICENSE](LICENSE) file for more information.
