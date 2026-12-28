#!/bin/sh
# Acceptance test: pip-pulse must behave exactly like "python3 -m pip list".
# Usage: sh tests/compare.sh
# Exit 0: every case is identical. Exit 1: the first difference is printed.
# PROGRAM=/path/to/program skips the build and tests that program instead.
# Needed: Debian or Ubuntu with Python 3.11 or newer in /usr/bin and the package python3-pip.
set -u
LC_ALL=C.UTF-8
export LC_ALL
unset PYTHONPATH PYTHONHOME PYTHONUSERBASE PYTHONNOUSERSITE PYTHONSAFEPATH VIRTUAL_ENV
for name in $(env | sed -n 's/^\(_*PIP_[A-Z_]*\)=.*/\1/p'); do unset "$name"; done
PIP_CONFIG_FILE=/dev/null
PIP_DISABLE_PIP_VERSION_CHECK=1
PIP_NO_CACHE_DIR=1
export PIP_CONFIG_FILE PIP_DISABLE_PIP_VERSION_CHECK PIP_NO_CACHE_DIR

least_cases=84
python=/usr/bin/python3
project=$(cd "$(dirname "$0")/.." && pwd) || exit 1

stop() {
    echo "compare.sh: $*" >&2
    exit 1
}

for tool in awk cmp env mktemp sed timeout; do
    command -v "$tool" > /dev/null 2>&1 || stop "the command $tool is missing"
done
[ -x "$python" ] || stop "$python is missing"
"$python" -c 'import sys; sys.exit(sys.version_info < (3, 11))' || stop "Python 3.11 or newer is needed"
pip_version=$("$python" -m pip --version 2> /dev/null | awk '{ print $2 }')
[ -n "$pip_version" ] || stop "pip is missing: the package python3-pip is needed"
python_name=$("$python" -c 'import sys; print("python%d.%d" % sys.version_info[:2])')
echo "original: pip $pip_version, $python_name (the program was specified with pip 24.0, python3.12)"

if [ -n "${PROGRAM:-}" ]; then
    program=$PROGRAM
else
    # The program must find the answer itself.
    if grep -rnE --include='*.blood' --exclude-dir=build --exclude-dir=.blood \
        'Process|spawn|command\(|execv|popen|Libc|\bextern\b' "$project"; then
        stop "the lines above start another program"
    fi
    command -v blood > /dev/null 2>&1 || stop "the command blood is missing"
    program=$project/build/pip-pulse
    mkdir -p "$project/build" || stop "cannot create $project/build"
    rm -f "$program"
    (cd "$project" && blood build pip_pulse.main --release -o build/pip-pulse) >&2 \
        || stop "the build failed"
fi
[ -x "$program" ] || stop "$program is not an executable file"

work=$(mktemp -d) || exit 1
work=$(cd "$work" && pwd -P) || exit 1
trap 'chmod -R u+rwx "$work" 2>/dev/null; rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM
cd "$work" || exit 1
cases=0
skipped=0

# show_difference CASE WHAT: print the first difference and stop.
show_difference() {
    echo "DIFFERENT: $1: $2"
    case $2 in
        "exit status")
            echo "  expected:  $(cat "$work/want.status")"
            echo "  pip-pulse: $(cat "$work/got.status")"
            ;;
        *)
            file=out
            [ "$2" = "error output" ] && file=err
            line=$(awk 'NR == FNR { a[NR] = $0; n = NR; next }
                { m = FNR; if (!(FNR in a) || a[FNR] != $0) { print FNR; found = 1; exit } }
                END { if (!found) print m + 1 }' "$work/want.$file" "$work/got.$file")
            [ -s "$work/want.$file" ] || line=1
            echo "  first different line: $line"
            echo "  expected:  $(sed -n "${line}p" "$work/want.$file")"
            echo "  pip-pulse: $(sed -n "${line}p" "$work/got.$file")"
            ;;
    esac
    exit 1
}

# judge CASE: compare the two results.
judge() {
    [ "$(cat "$work/got.status")" != 124 ] || stop "pip-pulse did not end within 60 seconds: $1"
    cmp -s "$work/want.out" "$work/got.out" || show_difference "$1" "standard output"
    cmp -s "$work/want.err" "$work/got.err" || show_difference "$1" "error output"
    cmp -s "$work/want.status" "$work/got.status" || show_difference "$1" "exit status"
    cases=$((cases + 1))
    echo "same: $1 ($(($(wc -l < "$work/want.out"))) lines, exit status $(cat "$work/want.status"))"
}

# pulse ARGUMENT...: run pip-pulse with the settings in $folder and $extra.
pulse() {
    (
        [ -z "$folder" ] || export VIRTUAL_ENV="$folder"
        exec env $extra timeout 60 "$program" "$@"
    ) > "$work/got.out" 2> "$work/got.err" < /dev/null
    echo $? > "$work/got.status"
}

# compare CASE [empty]: all formats, original against pip-pulse. $folder is the
# virtual environment (empty: none), $extra holds settings like PYTHONPATH=x.
# Without the word "empty" the original must print packages.
compare() {
    for format in "" --format=columns --format=freeze --format=json; do
        [ -n "$format" ] || [ "$1" = "this computer" ] || continue
        if [ -n "$folder" ]; then
            env $extra "$python" -m pip --python "$folder/bin/python3" list $format
        else
            env $extra "$python" -m pip list $format
        fi > "$work/want.out" 2> "$work/want.err" < /dev/null
        echo $? > "$work/want.status"
        [ "$(cat "$work/want.status")" = 0 ] || { cat "$work/want.err" >&2; stop "the original failed: $1"; }
        if [ "${2:-}" != empty ]; then
            [ "$(wc -c < "$work/want.out")" -gt 3 ] || stop "the original printed no packages: $1"
        fi
        pulse $format
        judge "$1${format:+, $format}"
    done
}

# own CASE STATUS ERROR-TEXT ARGUMENT...: a rule of pip-pulse itself.
own() {
    name=$1
    : > "$work/want.out"
    echo "$2" > "$work/want.status"
    printf '%s\n' "$3" > "$work/want.err"
    shift 3
    pulse "$@"
    judge "own rule: $name"
}

# new_env NAME [true]: an empty virtual environment, made by hand.
# "true" lets it see the packages of the system, too.
new_env() {
    folder=$work/$1
    extra=
    site=$folder/lib/$python_name/site-packages
    mkdir -p "$folder/bin" "$site" || exit 1
    ln -s "$python" "$folder/bin/python3" || exit 1
    printf 'home = /usr/bin\ninclude-system-site-packages = %s\n' "${2:-false}" > "$folder/pyvenv.cfg"
}

# package FOLDER ENTRY NAME VERSION: a package with a METADATA file.
package() {
    mkdir -p "$1/$2" || exit 1
    printf 'Metadata-Version: 2.1\nName: %s\nVersion: %s\nSummary: made up\n\nName: body\nVersion: 9\n' \
        "$3" "$4" > "$1/$2/METADATA"
}

# 1. The real computer.
folder=
extra=
compare "this computer"

# 2. Virtual environments.
new_env nothing
compare "an empty environment" empty
new_env system true
package "$site" made-up-1.dist-info made-up 1
package "$site" pip-0.1.dist-info pip 0.1
compare "an environment that sees the system"
new_env config
printf 'home = /usr/bin\nInclude-System-Site-Packages=false\n' > "$folder/pyvenv.cfg"
package "$site" one-1.dist-info one 1
package "$folder/local/lib/$python_name/dist-packages" two-1.dist-info two 1
package "$folder/lib/python3/dist-packages" three-1.dist-info three 1
package "$folder/lib/$python_name/dist-packages" four-1.dist-info four 1
compare "all folders of an environment"
if "$python" -m venv --without-pip "$work/real" > /dev/null 2>&1; then
    folder=$work/real
    extra=
    package "$folder/lib/$python_name/site-packages" one-1.dist-info one 1
    compare "an environment made by python3 -m venv"
else
    skipped=$((skipped + 1))
    echo "skipped: an environment made by python3 -m venv, because the module venv does not work"
fi

# 3. Names, order and widths.
new_env names
package "$site" Zed.Q-2.dist-info Zed.Q 2
package "$site" zed_a-1.dist-info ZED_A 1
package "$site" zeda-1.dist-info zeda 1
package "$site" zed0-1.dist-info zed0 1
package "$site" a__b.-c-1.dist-info A__b.-c 1
package "$site" folder_name-1.dist-info Another.Name 1
package "$site" noversion.dist-info noversion 7
package "$site" UPPER-1.DIST-INFO UPPER 1
package "$site" x-1.dist-info "$(printf 'long-%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20)x" 1
package "$site" accent-1.dist-info 'accént' 1
package "$site" python-3.dist-info python 3
package "$site" wsgiref-1.dist-info wsgiref 1
package "$site" argparse-1.dist-info argparse 1
package "$site" not-a-package.info nothing 1
compare "names and order"
new_env narrow
package "$site" b-1.dist-info b 1
compare "a name shorter than the heading"
new_env accents
package "$site" wide-1.dist-info 'ééééé-wide' 1
package "$site" b-1.dist-info b 1
compare "a wide name with accents"

# 4. Versions.
new_env versions
number=100
for version in 1.0 01.002.0 1.0-1 1.0.post 1.0-r2 1.0.rev3 1.0_post-04 1.0a 1.0.ALPHA-3 1.0_beta.2 \
    1.0b1 1.0c1 1.0rc 1.0.rc-05 1.0-preview_4 1.0pre 1.0.dev 1.0dev05 1.0-dev-2 2!1.0 0!1 v1.2 V1 \
    1.0rc1.post2.dev3+l.1 1.0a1-1 1.0a.dev1 1.0+Ab.01-x_Y 1.0+007 1.0+0a 2024.01.05 \
    99999999999999999999999.1 0 00.0; do
    number=$((number + 1))
    package "$site" "v$number-1.dist-info" "v$number" "$version"
done
package "$site" blanks-1.dist-info blanks ' 	 1.0  '
compare "versions"
case $pip_version in
    2[3].* | 24.0*)
        new_env odd-versions
        number=100
        for version in weird 1.x 1.0- 1..0 1.0+ 1.0+a..b 1.0+a_ 1.0a1b2 1.0.dev1.post1 1.0-1-1 .1 v 1! 1!!2 1.0-x '' '1.0 beta' 'V 1 '; do
            number=$((number + 1))
            package "$site" "v$number-1.dist-info" "v$number" "$version"
        done
        compare "versions that break the rules"
        ;;
    *)
        skipped=$((skipped + 1))
        echo "skipped: versions that break the rules, because pip $pip_version treats them differently"
        ;;
esac

# 5. The metadata files.
new_env metadata
mkdir "$site/dir-1.egg-info" "$site/both-1.dist-info" "$site/crlf-1.dist-info" "$site/case-1.dist-info" \
    "$site/inner-1.dist-info" "$site/broken-1.dist-info" "$site/twice-1.dist-info" "$site/tight-1.dist-info"
printf 'Name: dir\nVersion: 1\n' > "$site/dir-1.egg-info/PKG-INFO"
printf 'Name: file\nVersion: 2\n' > "$site/file-2.egg-info"
: > "$site/both-1.dist-info/METADATA"
printf 'Name: both\nVersion: 3\n' > "$site/both-1.dist-info/PKG-INFO"
printf 'Name: crlf\r\nVersion: 4\r\n\r\nx\r\n' > "$site/crlf-1.dist-info/METADATA"
printf 'nAmE:\t case\nVERSION:5' > "$site/case-1.dist-info/METADATA"
printf 'Summary: x\n Name: no\n\tVersion: no\nName: inner\nVersion: 6\n' > "$site/inner-1.dist-info/METADATA"
printf 'Name: broken\nVersion: 7\nno label here\nName: later\n' > "$site/broken-1.dist-info/METADATA"
printf 'Name: twice\nVersion: 8\nName: again\nVersion: 9\n' > "$site/twice-1.dist-info/METADATA"
printf 'Name:tight\nVersion:10\n' > "$site/tight-1.dist-info/METADATA"
compare "metadata files"

# 6. Entries that are left out with a warning.
new_env no-metadata
mkdir "$site/empty-1.dist-info"
package "$site" fine-1.dist-info fine 1
compare "a folder without metadata"
new_env no-name
mkdir "$site/late-1.dist-info"
printf 'no label here\nName: late\nVersion: 1\n' > "$site/late-1.dist-info/METADATA"
package "$site" fine-1.dist-info fine 1
compare "metadata without a name"
new_env left-over
package "$site" "~umpy-1.dist-info" numpy 1
package "$site" fine-1.dist-info fine 1
compare "a left-over folder with a wrong name"

# 7. PYTHONPATH, also with the same package in two folders.
new_env path
package "$site" twin_name-1.dist-info twin_name 1
package "$site" own-1.dist-info own 1
package "$work/path-a" Twin.Name-2.dist-info Twin.Name 2
package "$work/path-b" twin-name-3.dist-info twin-name 3
package "$work/path-b" only_b-1.dist-info only_b 1
printf '%s\n' "$work/never" > "$work/path-b/ignored.pth"
package "$work/never" never-1.dist-info never 1
extra="PYTHONPATH=$work/path-a:$work/path-b"
compare "PYTHONPATH with two folders"
package "$work/path-c" same-1.dist-info later 1
package "$work/path-d" same-2.dist-info earlier 1
extra="PYTHONPATH=$work/path-c:$work/path-d"
compare "two packages with the same folder name"
extra="PYTHONPATH=/nonexistent:./path-a/../path-b/:$work/path-a"
compare "PYTHONPATH with a relative folder"
package "$work" here-1.dist-info here 1
extra="PYTHONPATH=$work/path-a:"
compare "PYTHONPATH with an empty part"

# 8. Files that end in .pth.
new_env pth
package "$site" own-1.dist-info own 1
package "$work/pth-a" twin-1.dist-info twin 1
package "$work/pth-b" twin-2.dist-info twin 2
package "$site/below" below-1.dist-info below 1
package "$work/pth-hidden" hidden-1.dist-info hidden 1
printf '# comment\n\nimport sys\n%s  \n/nonexistent\nbelow\n' "$work/pth-b" > "$site/B.pth"
printf '%s' "$work/pth-a" > "$site/a.pth"
printf '%s\n' "$work/pth-hidden" > "$site/.hidden.pth"
printf '%s\n' "$work/pth-hidden" > "$work/pth-a/second.pth"
compare "files that end in .pth"

# 9. The folder of the user.
folder=
package "$work/home/.local/lib/$python_name/site-packages" user-1.dist-info user 1
package "$work/home/.local/lib/$python_name/site-packages" pip-0.2.dist-info pip 0.2
package "$work/base/lib/$python_name/site-packages" base-1.dist-info base 1
extra="HOME=$work/home"
compare "packages of the user"
extra="HOME=$work/home PYTHONNOUSERSITE=1"
compare "PYTHONNOUSERSITE"
extra="HOME=$work/home PYTHONNOUSERSITE=0"
compare "PYTHONNOUSERSITE with the value 0"
extra="HOME=$work/home PYTHONUSERBASE=$work/base"
compare "PYTHONUSERBASE"
new_env user true
extra="HOME=$work/home"
compare "packages of the user in an environment that sees the system"
new_env no-user
package "$site" one-1.dist-info one 1
extra="HOME=$work/home"
compare "packages of the user in an environment that does not see the system"

# 10. Editable installs.
new_env editable
for name in ed-a ed-b not-ed web; do package "$site" "$(echo "$name" | tr - _)-1.dist-info" "$name" 1; done
printf '{"dir_info": {"editable": true}, "url": "file:///srv/a%%20b/%%C3%%A9"}' > "$site/ed_a-1.dist-info/direct_url.json"
printf '{"url": "file:///srv/b", "dir_info": {"editable": true}}' > "$site/ed_b-1.dist-info/direct_url.json"
printf '{"dir_info": {}, "url": "file:///srv/c"}' > "$site/not_ed-1.dist-info/direct_url.json"
printf '{"archive_info": {}, "url": "https://example.org/w.whl"}' > "$site/web-1.dist-info/direct_url.json"
compare "editable installs"

# 11. Arguments. From here on: rules of pip-pulse, not of pip.
usage='usage: pip-pulse [--format=columns|--format=freeze|--format=json]
Prints the installed Python packages. It takes no other arguments.'
for argument in list --help --format=xml --outdated ''; do
    own "refuse the argument '$argument'" 2 "$usage" "$argument"
done
own "refuse two arguments" 2 "$usage" --format=json --format=json

# 12. Things that pip-pulse cannot answer: it says so and prints no packages.
new_env no-version
package "$site" a-1.dist-info a 1
mkdir "$site/b-1.dist-info"
printf 'Name: b\n' > "$site/b-1.dist-info/METADATA"
own "a package without a version" 2 "pip-pulse: no version in $site/b-1.dist-info"
new_env bad-bytes
mkdir "$site/b-1.dist-info"
printf 'Name: b\nVersion: 1\nAuthor: \377\n' > "$site/b-1.dist-info/METADATA"
own "metadata that is not UTF-8" 2 "pip-pulse: not valid UTF-8: $site/b-1.dist-info"
new_env egg-link
: > "$site/b.egg-link"
own "an .egg-link file" 2 "pip-pulse: eggs are not supported: $site/b.egg-link"
new_env no-python
rm "$folder/bin/python3"
own "an environment without python3" 2 "pip-pulse: cannot tell the Python version from $folder/bin/python3"
if [ "$(id -u)" = 0 ]; then
    skipped=$((skipped + 1))
    echo "skipped: a folder that may not be read, because this is the user root"
else
    new_env denied
    mkdir "$work/locked"
    chmod 0 "$work/locked"
    extra="PYTHONPATH=$work/locked"
    own "a folder that may not be read" 2 "pip-pulse: cannot read the folder $work/locked"
fi

# 13. A full disk behind standard output.
new_env full
package "$site" a-1.dist-info a 1
: > "$work/want.out"
: > "$work/got.out"
echo 'pip-pulse: cannot write to standard output' > "$work/want.err"
echo 1 > "$work/want.status"
VIRTUAL_ENV=$folder timeout 60 "$program" > /dev/full 2> "$work/got.err" < /dev/null
echo $? > "$work/got.status"
judge "own rule: standard output cannot be written"

[ "$cases" -ge "$least_cases" ] || stop "only $cases cases ran, at least $least_cases are needed"
echo "PASS: $cases cases identical, $skipped skipped"
