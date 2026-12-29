# pip-pulse

pip-pulse lists the installed Python packages on Linux. It is a fast drop-in replacement for `pip list` (`python3 -m pip list`, the same as `pip3 list`) in the columns, freeze and json formats: the same output, more than 100 times faster. It is written in the Blood language.

The original needs about 450 to 630 ms per call, because it starts Python and pip. pip-pulse reads the package metadata itself and never starts Python, pip or any other program. See the speed numbers below.

pip-pulse reads five environment variables: `PYTHONPATH`, `VIRTUAL_ENV`, `PYTHONUSERBASE`, `HOME` and `PYTHONNOUSERSITE`.

## Build

pip-pulse is a Blood package (Blood 0.0.25). Run this in the project folder:

```sh
mkdir -p build
blood build pip_pulse.main --release -o build/pip-pulse
```

The program is then `build/pip-pulse`.

## Run

```sh
build/pip-pulse
build/pip-pulse --format=columns
build/pip-pulse --format=freeze
build/pip-pulse --format=json
```

No argument means `--format=columns`. The three formats are:

- `columns`: a table with the heading `Package` and `Version`. When a package is an editable install, a third column `Editable project location` is added.
- `freeze`: one line `NAME==VERSION` for each package.
- `json`: one line of JSON, for example `[{"name": "a", "version": "1"}]`.

Any other argument, an empty one, or two arguments print a short usage text and exit with status 2:

```sh
build/pip-pulse list
echo $?
```

## Exit statuses

| Status | Meaning |
|---|---|
| 0 | The table, the freeze lines or the JSON were written. Warnings may appear on error output. |
| 1 | Standard output cannot be written. Error output: `pip-pulse: cannot write to standard output`. |
| 2 | Wrong arguments, or pip-pulse refuses a case it does not support. Error output: the usage text or `pip-pulse: ` and the reason. |

Warnings on error output do not change the status. A package with no name is skipped with `WARNING: Skipping INFO due to invalid metadata entry 'name'`, and a folder with a wrong name is skipped with `WARNING: Ignoring invalid distribution KEY (FOLDER)`.

## Speed

From `docs/speed.md`: 20 runs per format, median times, 150 packages, pip 24.0, AMD Ryzen 5 4600H.

| format | pip list, median ms | pip-pulse, median ms | ratio |
|---|---|---|---|
| columns | 507.6 | 4.4 | 115.9 |
| freeze | 469.4 | 3.9 | 119.5 |
| json | 464.6 | 4.4 | 105.9 |

## Tests

Unit tests and checks, run in the project folder:

```sh
blood check .
blood lint .
blood test .
```

Acceptance test: `tests/compare.sh` runs the program and `python3 -m pip list` on the same cases and compares standard output, error output and exit status. It builds the program first.

```sh
sh tests/compare.sh
```

It needs Debian or Ubuntu (Linux Mint works too), Python 3.11 or newer in `/usr/bin`, the package `python3-pip`, and the `blood` command. It exits with status 0 when every case is identical and prints `PASS: 91 cases identical, 0 skipped` on the test computer. It does not run on macOS.

Speed test: `tests/speed.sh` builds the program, checks that both programs print the same, and measures both in turns, 20 runs per format. It needs bash 5 or newer.

```sh
sh tests/speed.sh
```

## What it does not do

These are the known limits of pip-pulse:

- Only pip 24.0 was tested. Newer pip versions print some version texts differently, and Python below 3.11 searches for packages in another way.
- Python is always `/usr/bin/python3` of Debian, Ubuntu or Mint, or the environment in `VIRTUAL_ENV`. A `python3` found elsewhere in `PATH` is not used. An environment that sees the system packages always gets those of `/usr`.
- Inside an environment, the original is the pip of that environment. When its pip has another version, the output may differ.
- Two entries of one package in one folder: pip-pulse uses the first one by bytes, pip uses the one the file system names first. Two packages with the same sort key in one folder, and several warnings, may come in another order.
- `import` lines in `.pth` files, `sitecustomize.py` and `PYTHONHOME` can change the search in Python. pip-pulse ignores them.
- Settings of pip (`pip.conf`, `PIP_FORMAT` and others) are ignored. All other options of `pip list` are refused with status 2.
- A damaged `direct_url.json`, or an editable URL that does not start with `file://`, counts as "not editable". pip prints a warning or stops. pip also cuts a URL at `?` or `#` and removes the host `localhost`.
- A `.pth` file that is not UTF-8 makes Python stop. pip-pulse goes on.
- Old eggs (`.egg`, `.egg-link`) are refused with status 2. Files in the place of a search folder, such as zip files, are refused too. pip reads zip files and ignores other files. A folder that ends with `.EGG` in capital letters is read like any other.
- A name or a version on two lines, tabs in a name, capital letters outside `A` to `Z` in a canonical name, blanks other than space and tab around a version, a first header line that starts with `From `, lines that end with a lone `\r`, and a `PYTHONPATH` part that starts with `//` are not handled like pip.
- When `HOME` is not set, pip asks the user database. pip-pulse then has no user folder.
- On a terminal, pip colours its warnings. pip-pulse does not.

## Licence

MIT. See `LICENSE`.
