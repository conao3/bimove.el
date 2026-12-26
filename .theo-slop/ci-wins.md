# CI execution time

One opportunity applies to all three jobs in `.github/workflows/test.yml`.
Remove `conao3/setup-keg@v2.0.1` and refresh the action lock in a separate
workflow change. The Makefile invokes Emacs directly with built-in libraries.
Lint and ten test runs succeed without Keg on Emacs 30.1.

The action defaults to snapshot. Its archive download alone took 0.544544,
0.650193 and 0.326875 seconds in this VM (HTTP 200, 82712 bytes each).

```sh
for i in {1..3}; do
  curl -q -fsSL -o /dev/null -w '%{http_code} %{size_download} %{time_total}\n' https://github.com/conao3/keg.el/archive/refs/heads/master.zip
done
```

At the sample median the avoided transfer costs 0.544544 seconds per job,
or 1.633632 aggregate runner seconds per matrix. This local estimate excludes
queue time, action startup, extraction and version checking. Parallel jobs
can overlap. GitHub runner savings depend on network conditions.

The three Emacs versions exercise distinct builds. Only one test step runs
per job. No project dependency downloads, explicit Nix or Cargo builds,
source-built tools or forced serial job limits appear in the workflow.
PR concurrency cancellation and job timeouts are absent. Their savings
depend on superseded or stalled runs and remain unquantified.
All three action references use release tags. Workflow and lock stay unchanged.
