# Stage 1 test and source audit

All 31 tests have failure conditions. Two overlay checks accept an empty result.
Both tests retain independent coverage and warrant stronger assertions pending
Stage 2 review.

* **T1** in `bimove-tests.el:116-126` checks a wrapped continuation. The positive
  start offset comes from fixture setup. With no highlights, `seq-every-p`
  succeeds without comparing any overlay starts.
* **T2** in `bimove-tests.el:212-226` checks a narrowed buffer. After moving
  down, an empty list skips every bounds assertion in `dolist`. Point and the
  row vector can still be correct.

For each case, assert that the overlay list is nonempty before checking bounds.
The following isolated probe passes both tests with highlights disabled.

```sh
emacs -Q --batch -L . -l bimove-tests.el --eval "(cl-letf (((symbol-function 'bimove--add-overlay) #'ignore)) (ert-run-tests-batch-and-exit '(member bimove-visible-continuation bimove-starts-within-a-narrowed-buffer)))"
```

The movement commands expose opposite directions through shared logic.
The before-change adapter accepts two hook arguments while the other exit
hooks take none. Comments explain redisplay, folding and test constraints.
Review found no redundant wrappers, repeated-code comments, dead paths,
duplicated logic, fixed sleeps or confirmed runtime defects.
