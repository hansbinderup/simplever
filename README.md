# simplever

A [blazingly fast](#benchmarks) GitHub Action that gives you the next version number. No commit rules, no dependencies, and it never writes to your repository.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset=".github/assets/version-dark.svg">
  <img alt="In version 2.0.15 you choose 2.0, and 15 is counted from your git tags." src=".github/assets/version-light.svg" width="480">
</picture>

## Quick start

**1. Choose a release line** in `.github/simplever.yml`:

```yaml
version: 2.0
```

**2. Use the version** in a workflow, and push the tag when the release is ready:

```yaml
name: release
on: workflow_dispatch
permissions:
  contents: write # to push the tag
concurrency: release # two runs at once would get the same version
jobs:
  release:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v6
      - id: version
        uses: hansbinderup/simplever@v1

      # Build and test here

      - env:
          TAG: ${{ steps.version.outputs.tag }}
        run: |
          git tag "$TAG"
          git push origin "$TAG"
```

The first run releases `v2.0.0`, the next one `v2.0.1`. When you are ready for 2.1, change `version` to `2.1`.

## How it counts

The next version is the highest tag on the line plus one.

| Tags | `version` | Next version |
| --- | --- | --- |
| none | `2.0` | 2.0.0 |
| `v2.0.3` | `2.0` | 2.0.4 |
| `v2.0.3` | `2.1` | 2.1.0 |

Tags for other lines and pre-releases such as `v2.0.4-rc.1` are ignored. The number only moves on when you push a tag, so a run that fails before that does not use one up.

## Settings

Put these in `.github/simplever.yml`, or set them under `with:` in the workflow. Only `version` is required.

| Name | Example | What it does |
| --- | --- | --- |
| `version` | `2.0` | The release line to count on |
| [`start`](#start-from-a-given-version) | `2.0.15` | Lowest version for a line |
| [`max`](#stop-at-a-limit) | `255` | Highest value for the last number |
| [`tag-prefix`](#change-the-tag-prefix) | `release-` | Text in front of the version in tags, `v` by default |

To use another config file, set `config` in the workflow to its path.

If a setting is in both places, the workflow wins. With `version` in the workflow, you do not need a config file:

```yaml
- id: version
  uses: hansbinderup/simplever@v1
  with:
    version: "2.0"
```

> [!IMPORTANT]
> Quote `version` in workflows. Without quotes, YAML turns `2.10` into `2.1`. The config file does not need quotes.

## Outputs

Read them as `steps.version.outputs.<name>`.

| Name | Example | What it is |
| --- | --- | --- |
| `version` | `2.0.15` | The next version |
| `tag` | `v2.0.15` | The next version with the tag prefix |
| `previous-tag` | `v2.0.14` | Highest existing tag on the line, empty if there is none |
| `major` | `2` | First number |
| `minor` | `0` | Second number |
| `patch` | `15` | Third number |
| `bugfix` | empty | Fourth number, for versions with [four numbers](#use-four-numbers) |

## Guides

### Start from a given version

Use `start` when a project already has releases that are not in its tags. It takes one version per line:

```yaml
version: 2.0
start:
  - 2.0.15
  - 2.1.3
```

| Tags | `version` | Next version |
| --- | --- | --- |
| `v2.0.3` | `2.0` | 2.0.15 |
| `v2.0.15` | `2.0` | 2.0.16 |
| `v2.0.15` | `2.1` | 2.1.3 |
| `v2.0.15` | `2.2` | 2.2.0 |

Tags take over once they reach the start version, so you can leave old entries in the list.

In a workflow, write one version per row. This replaces the whole list in the config file:

```yaml
start: |
  2.0.15
  2.1.3
```

### Stop at a limit

Use `max` when the last number has to fit somewhere, such as a `uint8`:

```yaml
version: 2.0
max: 255
```

2.0.255 is allowed. After that the action fails, and you move on to a new line such as 2.1. The numbers you set in `version` are not limited.

### Pass the numbers to a compiler

```yaml
- env:
    MAJOR: ${{ steps.version.outputs.major }}
    MINOR: ${{ steps.version.outputs.minor }}
    PATCH: ${{ steps.version.outputs.patch }}
  run: cmake -B build -DVERSION_MAJOR="$MAJOR" -DVERSION_MINOR="$MINOR" -DVERSION_PATCH="$PATCH"
```

### Use four numbers

Set `version` to three numbers, and the action counts a fourth:

```yaml
version: 2.0.1
```

This gives 2.0.1.0, then 2.0.1.1. The fourth number is in the `bugfix` output, and entries in `start` need four numbers for such a line.

> [!NOTE]
> Four numbers are not valid [semantic versioning](https://semver.org), so some package registries reject them.

### Change the tag prefix

```yaml
version: 2.0
tag-prefix: release-
```

| `tag-prefix` | Tag |
| --- | --- |
| `v` | `v2.0.15` |
| `release-` | `release-2.0.15` |
| `""` | `2.0.15` |

A prefix can contain letters, digits, `.`, `_`, `/` and `-`.

### Version several projects in one repository

Each prefix is counted on its own. Give every project a config file with its own prefix, such as `app/simplever.yml`:

```yaml
version: 2.0
tag-prefix: app/v
```

Then point to the files in the workflow:

```yaml
- id: app
  uses: hansbinderup/simplever@v1
  with:
    config: app/simplever.yml
- id: firmware
  uses: hansbinderup/simplever@v1
  with:
    config: firmware/simplever.yml
```

## Troubleshooting

When something is wrong, the step fails and sets no outputs.

| Message | What to do |
| --- | --- |
| `no version input and no config file` | Add `.github/simplever.yml` or set `version`. Check that `actions/checkout` runs first. |
| `version must look like 2.0 or 2.0.1` | Use two or three numbers, without a prefix or leading zeros. |
| `start versions must look like…` | Write full versions, such as `2.0.15` and not `2.0`. |
| `start has more than one version` | Keep one entry per line. |
| `max must be a whole number` | Use a number such as `255`. |
| `next version … is above max` | Move on to a new line, or raise `max`. |
| `expected 'version:', 'max:'…` | Fix the row in the message. The file takes only `version`, `start`, `max` and `tag-prefix`, plus comments. |
| `duplicate key` | Remove the repeated setting. |
| `invalid tag-prefix` | Use only the [allowed characters](#change-the-tag-prefix). |
| `could not read tags from origin` | Run `actions/checkout` first, with access to the repository. |

**The version did not change.** The tag was not pushed. The action never creates tags itself.

**Running a release again gave a new version.** The tag from the first run counts, even for the same commit.

## Good to know

- Works on Linux, macOS and Windows runners.
- `fetch-depth: 0` is not needed, because tags are read from `origin`.
- The action itself only needs `contents: read`.
- Each number can have up to nine digits.

## Benchmarks

One million tags in about 1.5 seconds. Your repository probably takes 0.01.

| Tags | On many lines | On one line |
| ---: | ---: | ---: |
| 1,000 | 0.01 s | 0.01 s |
| 10,000 | 0.02 s | 0.03 s |
| 100,000 | 0.15 s | 0.18 s |
| 1,000,000 | 1.32 s | 1.54 s |

Best of three runs on two cores of a 2.8 GHz Intel Xeon, with a local repository. On GitHub, add the time to download the list of tags, which is about 6 MB for 100,000 tags.

Run them yourself with `bash benchmark.sh`, or `bash benchmark.sh 5000` for a given number of tags.

## Development

`bash test.sh` runs the tests in a temporary repository. You only need Bash, awk and git.

## License

[MIT](LICENSE)
