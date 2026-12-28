# Speed

Command: `sh tests/speed.sh` (run on the Linux laptop through the mirror, with the default 20 runs)

Date: 2026-12-28

Exit status of the run: 0

Output, complete and unchanged:

```
ok: built pip_pulse.main -> build/pip-pulse
computer: AMD Ryzen 5 4600H with Radeon Graphics
packages: 150
original: pip 24.0

| format | runs | pip list, median ms | pip-pulse, median ms | ratio |
|---|---|---|---|---|
| columns | 20 | 507.6 | 4.4 | 115.9 |
| freeze | 20 | 469.4 | 3.9 | 119.5 |
| json | 20 | 464.6 | 4.4 | 105.9 |
```
