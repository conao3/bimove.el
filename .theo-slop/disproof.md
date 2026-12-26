# Stage 2 independent review

Pinned Stage 1 commit `53480ad644f942469ff6ff30b498dc5a19e7a731`.

Both findings survived as test coverage gaps. The unmodified package produced
the expected highlights. No runtime bug was established.

## Counterexamples tested

Other tests count overlays, so disabling them globally could overstate the
impact of these gaps. On Debian 13 with Emacs 30.1 nox, I loaded the source
and ran all 31 ERT tests with four in-memory variants of
`bimove--add-overlay`. The wrapper delegated unchanged in the control.

| Skip creation when | Passed | Failed |
| --- | ---: | ---: |
| Never | 31 | 0 |
| Window starts after point-min | 31 | 0 |
| Buffer is narrowed | 31 | 0 |
| Always | 26 | 5 |

Global suppression failed the empty-buffer, final-empty-row, one-row,
origin-window ownership and two-row tests. Neither audited test failed.
To reproduce, run this from a clean checkout with each condition.

```sh
for cond in nil '(> (window-start) (point-min))' '(buffer-narrowed-p)' t; do
  emacs -Q --batch -L . -l bimove-tests.el --eval "
    (let ((orig (symbol-function 'bimove--add-overlay)))
      (cl-letf (((symbol-function 'bimove--add-overlay)
                 (lambda (&rest args)
                   (if $cond (message \"DROP %S\" args) (apply orig args)))))
        (ert-run-tests-batch-and-exit t)))"
done
```

## T1 survived | bimove-visible-continuation

At `bimove-tests.el:116-126`, vertical motion establishes a positive offset
before mode activation. Suppressing highlights when the window starts past
point-min dropped ranges 40 to 79, 79 to 118 and 118 to 161. The offset
still passed. With no tagged overlays, `seq-every-p` never checked a start.
The separate wrapped-row test checks movement only.

## T2 survived | bimove-starts-within-a-narrowed-buffer

At `bimove-tests.el:212-226`, suppressing highlights while narrowed removed
both initial highlights and the midpoint highlight from 15 to 18 after
`bimove-low`. The vector [10 15 18] and final point 15 remained correct.
The empty `dolist` checked neither endpoint. The two-row test counts an
overlay in an unrestricted buffer, so it missed this regression.

In both cases, capture `bimove-test-overlays` once and require a nonempty
result before checking the same list's bounds. Avoid hardcoding screen
geometry. The helper filters accessible overlays by the bimove property,
so this guard alone cannot rule out extra overlays wholly outside a restriction.

## Scope and exclusions

Mode setup and movement both reach `bimove--show-midpoint`, which clears
old highlights, always requests a midpoint overlay and moves point separately.
The README documents highlighting. Reviewed the API snapshot, definitions,
keymap and callers. Both recommendations concern only test assertions.
Preserve the feature, group, mode function and variable, hook, map, commands,
bindings, option and faces. No consumer changes are needed.

No child sleeps or timeout victims were present. Recomputing the ten paired
log ratios in `10wh.md` gives 1.0186x with a 95% lower bound of 0.8642x,
below 1.5x. Reject the motion optimization. The Makefile runs Emacs directly
without Keg. The transfer samples in `ci-wins.md` do not establish a
deterministic job speedup. Leave CI and its lock unchanged. Counts cover
the two findings in `audit.json`.
