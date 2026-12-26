;;; bimove-tests.el --- Test definitions for bimove  -*- lexical-binding: t; -*-

;; Copyright (C) 2024  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; URL: https://github.com/conao3/bimove.el

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; Test definitions for `bimove'.


;;; Code:

(require 'cl-lib)
(require 'ert)
(require 'bimove)
(require 'seq)

(defmacro bimove-test-with-buffer (text &rest body)
  "Display TEXT in a temporary buffer and evaluate BODY."
  (declare (indent 1))
  `(save-window-excursion
     (delete-other-windows)
     (with-temp-buffer
       (switch-to-buffer (current-buffer))
       (insert ,text)
       (goto-char (point-min))
       (set-window-start (selected-window) (point-min))
       ,@body)))

(defun bimove-test-overlays ()
  "Return the search overlays in the current buffer."
  (seq-filter (lambda (overlay) (overlay-get overlay 'bimove))
              (overlays-in (point-min) (point-max))))

(ert-deftest bimove-two-rows ()
  (should (equal
           (bimove-test-with-buffer "first\nsecond"
                                    (bimove-mode 1)
                                    (let ((start (line-number-at-pos)))
                                      (bimove-low)
                                      (list start (line-number-at-pos) (length (bimove-test-overlays)))))
           '(1 2 1))))

(ert-deftest bimove-moves-up ()
  (should (equal
           (bimove-test-with-buffer "one\ntwo\nthree\nfour\nfive"
                                    (bimove-mode 1)
                                    (let ((start (line-number-at-pos)))
                                      (bimove-high)
                                      (list start (line-number-at-pos))))
           '(3 1))))

(ert-deftest bimove-confirms ()
  (should (equal
           (bimove-test-with-buffer "界界界\nlast"
                                    (bimove-mode 1)
                                    (execute-kbd-macro (kbd "n RET"))
                                    (list (line-number-at-pos) bimove-mode (bimove-test-overlays)))
           '(2 nil nil))))

(ert-deftest bimove-cancels ()
  (should (equal
           (bimove-test-with-buffer "界界界\nlast"
                                    (forward-char 2)
                                    (let ((other (make-overlay (point-min) (point))))
                                      (bimove-mode 1)
                                      (condition-case nil
                                          (execute-kbd-macro (kbd "n C-g"))
                                        (quit nil))
                                      (list (current-column) bimove-mode (bimove-test-overlays)
                                            (eq (overlay-buffer other) (current-buffer)))))
           '(4 nil nil t))))

(ert-deftest bimove-overlays-belong-to-origin-window ()
  (should (equal
           (bimove-test-with-buffer "界界界\nmiddle\nlast"
                                    (let ((window (selected-window))
                                          (other (split-window-right)))
                                      (set-window-point other (point-max))
                                      (bimove-mode 1)
                                      (prog1
                                          (list (length (bimove-test-overlays))
                                                (seq-every-p
                                                 (lambda (overlay) (eq (overlay-get overlay 'window) window))
                                                 (bimove-test-overlays))
                                                (= (window-point other) (point-max)))
                                        (bimove-mode -1))))
           '(3 t t))))

(ert-deftest bimove-wrapped-row ()
  (should (equal
           (bimove-test-with-buffer (make-string (window-body-width) ?日)
                                    (let ((continuation (save-excursion (vertical-motion 1) (point))))
                                      (bimove-mode 1)
                                      (unless (= (point) continuation)
                                        (bimove-low))
                                      (list (= (point) continuation) (> (current-column) 0)
                                            (= (line-number-at-pos) 1))))
           '(t t t))))

(ert-deftest bimove-visible-continuation ()
  (bimove-test-with-buffer (make-string (* 2 (window-body-width)) ?日)
                           (vertical-motion 1)
                           (set-window-start (selected-window) (point))
                           (let ((start (point)))
                             (bimove-mode 1)
                             (should (> start (point-min)))
                             (let ((overlays (bimove-test-overlays)))
                               (should overlays)
                               (dolist (overlay overlays)
                                 (should (>= (overlay-start overlay) start)))))))

(ert-deftest bimove-final-empty-row ()
  (should (equal
           (bimove-test-with-buffer "first\n"
                                    (cl-letf (((symbol-function 'pos-visible-in-window-p)
                                               (lambda (pos &rest _args) (= pos (point-max)))))
                                      (bimove-mode 1)
                                      (bimove-low))
                                    (let ((overlays (bimove-test-overlays)))
                                      (list (= (point) (point-max))
                                            (length overlays)
                                            (stringp (overlay-get (car overlays) 'after-string)))))
           '(t 1 t))))

(ert-deftest bimove-empty-buffer ()
  (should (equal
           (bimove-test-with-buffer ""
                                    (bimove-mode 1)
                                    (let ((active (length (bimove-test-overlays))))
                                      (bimove-quit)
                                      (list active bimove-mode (bimove-test-overlays))))
           '(1 nil nil))))

(ert-deftest bimove-edit-clears-search ()
  (should (equal
           (bimove-test-with-buffer "first\nsecond"
                                    (bimove-mode 1)
                                    (insert "new ")
                                    (list bimove-mode (bimove-test-overlays)))
           '(nil nil))))

(ert-deftest bimove-major-mode-change-clears-search ()
  (should (equal
           (bimove-test-with-buffer "first\nsecond"
                                    (bimove-mode 1)
                                    (text-mode)
                                    (list bimove-mode (bimove-test-overlays)))
           '(nil nil))))

(ert-deftest bimove-deleting-origin-window-clears-search ()
  (should (equal
           (bimove-test-with-buffer "first\nsecond\nthird"
                                    (let ((owner (selected-window))
                                          (other (split-window-right)))
                                      (bimove-mode 1)
                                      (select-window other)
                                      (delete-window owner)
                                      (run-hook-with-args 'window-state-change-functions (selected-frame))
                                      (list bimove-mode (bimove-test-overlays))))
           '(nil nil))))

(ert-deftest bimove-replacing-origin-buffer-clears-search ()
  (should (equal
           (bimove-test-with-buffer "first\nsecond\nthird"
                                    (let ((buffer (current-buffer)))
                                      (bimove-mode 1)
                                      (with-temp-buffer
                                        (switch-to-buffer (current-buffer))
                                        (run-hook-with-args 'window-state-change-functions (selected-frame)))
                                      (with-current-buffer buffer
                                        (list bimove-mode (bimove-test-overlays)))))
           '(nil nil))))

(ert-deftest bimove-narrowing-clears-search ()
  (should (equal
           (bimove-test-with-buffer "first\nsecond\nthird"
                                    (bimove-mode 1)
                                    (narrow-to-region 1 7)
                                    (run-hook-with-args 'pre-redisplay-functions (selected-window))
                                    (save-restriction
                                      (widen)
                                      (list bimove-mode (bimove-test-overlays))))
           '(nil nil))))

(ert-deftest bimove-widening-clears-search-before-moving ()
  (should (equal
           (bimove-test-with-buffer "first\nsecond\nthird"
                                    (narrow-to-region 1 14)
                                    (bimove-mode 1)
                                    (widen)
                                    (let ((position (point)))
                                      (bimove-low)
                                      (list (= (point) position) bimove-mode (bimove-test-overlays))))
           '(t nil nil))))

(ert-deftest bimove-starts-within-a-narrowed-buffer ()
  (bimove-test-with-buffer "outside\nalpha\nbravo\noutside"
                           (let ((beg 10)
                                 (end 18)
                                 (owner (selected-window)))
                             ;; Preserve an old window start beyond the new, narrower region.
                             (set-window-start owner (point-max))
                             (narrow-to-region beg end)
                             (bimove-mode 1)
                             (should (= (point) beg))
                             (should (equal bimove--rows (vector beg 15 end)))
                             (bimove-low)
                             (let ((overlays (bimove-test-overlays)))
                               (should overlays)
                               (dolist (overlay overlays)
                                 (should (<= beg (overlay-start overlay) (overlay-end overlay) end))))
                             (should (= (point) 15)))))

(ert-deftest bimove-lands-after-an-invisible-prefix ()
  (bimove-test-with-buffer "hidden\nvisible\nlast"
                           (put-text-property (point-min) 8 'invisible t)
                           (bimove-mode 1)
                           (should (= (point) 8))
                           (bimove-low)
                           (should (= (point) 16))
                           (should-not (invisible-p (point)))))

(ert-deftest bimove-skips-folded-rows ()
  (bimove-test-with-buffer "one\nhidden\nfolded\nlast"
                           (let ((fold (make-overlay 5 19)))
                             (overlay-put fold 'invisible t)
                             (bimove-mode 1)
                             (should (= (point) 1))
                             (execute-kbd-macro (kbd "n"))
                             (should (= (point) 19))
                             (execute-kbd-macro (kbd "C-g"))
                             (should-not bimove-mode)
                             (should (= (point) 1))
                             (should (overlay-buffer fold)))))

(ert-deftest bimove-all-invisible-is-an-empty-range ()
  (bimove-test-with-buffer "hidden content"
                           (put-text-property (point-min) (point-max) 'invisible t)
                           (bimove-mode 1)
                           (should (= (point) (point-max)))
                           (should (equal bimove--rows (vector (point-max) (point-max))))
                           (bimove-high)
                           (bimove-low)
                           (should (= (point) (point-max)))
                           (execute-kbd-macro (kbd "C-g"))
                           (should (= (point) (point-min)))
                           (should-not (bimove-test-overlays))))

(ert-deftest bimove-stops-before-using-stale-folded-rows ()
  (bimove-test-with-buffer "one\nfolded\nlast"
                           (let ((fold (make-overlay 5 12)))
                             (bimove-mode 1)
                             (overlay-put fold 'invisible t)
                             (let ((position (point)))
                               (bimove-low)
                               (should (= (point) position))
                               (should-not bimove-mode)
                               (should-not (bimove-test-overlays))
                               (should (overlay-buffer fold))))))

(ert-deftest bimove-stops-after-window-scroll ()
  (bimove-test-with-buffer (make-string (* 3 (window-body-width)) ?x)
                           (bimove-mode 1)
                           (let ((position (point)))
                             (set-window-start nil position)
                             (bimove-low)
                             (should (= (point) position))
                             (should-not bimove-mode)
                             (should-not (bimove-test-overlays)))))

(ert-deftest bimove-stops-after-window-resize ()
  (bimove-test-with-buffer "first\nsecond\nthird"
                           (bimove-mode 1)
                           (split-window-below)
                           (run-hook-with-args 'window-state-change-functions (selected-frame))
                           (should-not bimove-mode)
                           (should-not (bimove-test-overlays))))

(ert-deftest bimove-one-row-retains-ordinary-unbound-keys ()
  (bimove-test-with-buffer "a single row"
                           (let ((ordinary-g (key-binding (kbd "g"))))
                             (bimove-mode 1)
                             (should (eq (key-binding (kbd "g")) ordinary-g))
                             (execute-kbd-macro (kbd "n p r"))
                             (should (= (point) (point-min)))
                             (should (= (length (bimove-test-overlays)) 1))
                             (execute-kbd-macro (kbd "q"))
                             (should-not (bimove-test-overlays)))))

(ert-deftest bimove-navigation-keys-are-local-to-the-search-window ()
  (bimove-test-with-buffer "one\ntwo\nthree"
                           (let* ((owner (selected-window))
                                  (other (split-window-right))
                                  (normal-n (key-binding (kbd "n")))
                                  (normal-quit (key-binding (kbd "C-g"))))
                             (set-window-point other (point-max))
                             (bimove-mode 1)
                             (should (eq (key-binding (kbd "n")) 'bimove-low))
                             (should (eq (key-binding (kbd "C-g")) 'bimove-cancel))
                             (select-window other)
                             (should (eq (key-binding (kbd "n")) normal-n))
                             (should (eq (key-binding (kbd "C-g")) normal-quit))
                             (should (= (point) (point-max)))
                             (select-window owner)
                             (execute-kbd-macro (kbd "C-g"))
                             (should-not bimove-mode)
                             (should (eq (key-binding (kbd "n")) normal-n))
                             (should (eq (key-binding (kbd "C-g")) normal-quit))
                             (should-not (bimove-test-overlays))
                             (should-not (memq (current-buffer) bimove--active-buffers)))))

(ert-deftest bimove-reset-restores-the-range-without-changing-origin ()
  (bimove-test-with-buffer "one\ntwo\nthree\nfour\nfive"
                           (let ((origin (+ (point-min) 1)))
                             (goto-char origin)
                             (bimove-mode 1)
                             (execute-kbd-macro (kbd "p r n"))
                             (should (= (line-number-at-pos) 4))
                             (execute-kbd-macro (kbd "C-g"))
                             (should (= (point) origin)))))

(ert-deftest bimove-option-records-confirmed-origin ()
  (bimove-test-with-buffer "one\ntwo\nthree"
                           (let ((bimove-push-mark-on-confirm t)
                                 (origin (+ (point-min) 1)))
                             (set-mark (point-max))
                             (deactivate-mark)
                             (goto-char origin)
                             (bimove-mode 1)
                             (execute-kbd-macro (kbd "n RET"))
                             (should (= (line-number-at-pos) 3))
                             (should (= (mark t) origin))
                             (should-not mark-active)
                             (should (= (marker-position (car mark-ring)) (point-max))))))

(ert-deftest bimove-option-does-not-record-canceled-or-unchanged-origin ()
  (bimove-test-with-buffer "one"
                           (let ((bimove-push-mark-on-confirm t))
                             (set-mark (point-max))
                             (deactivate-mark)
                             (bimove-mode 1)
                             (execute-kbd-macro (kbd "q"))
                             (should (= (mark t) (point-max)))
                             (goto-char (1+ (point-min)))
                             (bimove-mode 1)
                             (execute-kbd-macro (kbd "C-g"))
                             (should (= (mark t) (point-max)))
                             (should-not mark-ring))))

;; Batch redisplay neither scrolls nor hscrolls, so these tests check the state
;; that controls it.
(ert-deftest bimove-suspends-the-scroll-margin-during-a-search ()
  (let ((default-margin (default-value 'scroll-margin)))
    (unwind-protect
        (progn
          (setq-default scroll-margin 4)
          (dolist (leave '(bimove-quit bimove-cancel text-mode))
            (bimove-test-with-buffer "one\ntwo\nthree"
                                     (bimove-mode 1)
                                     (should (= scroll-margin 0))
                                     (should (= (default-value 'scroll-margin) 4))
                                     (funcall leave)
                                     (should-not bimove-mode)
                                     (should-not (local-variable-p 'scroll-margin))
                                     (should (= scroll-margin 4)))))
      (setq-default scroll-margin default-margin))))

(ert-deftest bimove-restores-a-buffer-local-scroll-margin ()
  (bimove-test-with-buffer "one\ntwo\nthree"
                           (setq-local scroll-margin 4)
                           (bimove-mode 1)
                           (should (= scroll-margin 0))
                           (bimove-mode 1)
                           (bimove-quit)
                           (should (local-variable-p 'scroll-margin))
                           (should (= scroll-margin 4))))

(ert-deftest bimove-continues-after-automatic-horizontal-scrolling ()
  (bimove-test-with-buffer (mapconcat #'identity
                                      (make-list 3 (make-string 200 ?x)) "\n")
                           (setq truncate-lines t)
                           (goto-char 150)
                           (set-window-hscroll nil 100)
                           (bimove-mode 1)
                           (should (= (line-number-at-pos) 2))
                           ;; Redisplay does this when point moves to the start of a row.
                           (set-window-hscroll nil 0)
                           (run-hook-with-args 'pre-redisplay-functions (selected-window))
                           (should bimove-mode)
                           (bimove-low)
                           (should bimove-mode)
                           (should (= (line-number-at-pos) 3))
                           (bimove-cancel)
                           (should (= (point) 150))))

(ert-deftest bimove-setup-failure-removes-hooks-and-highlights ()
  (bimove-test-with-buffer "one\ntwo\nthree"
                           (cl-letf (((symbol-function 'bimove--add-overlay)
                                      (let ((add-overlay (symbol-function 'bimove--add-overlay)))
                                        (lambda (&rest args)
                                          (apply add-overlay args)
                                          (error "Failed to display midpoint")))))
                             (should-error (bimove-mode 1)))
                           (should-not bimove-mode)
                           (should-not (bimove-test-overlays))
                           (should-not (memq (current-buffer) bimove--active-buffers))
                           (should-not (memq #'bimove--validate-search pre-redisplay-functions))
                           (should-not (local-variable-p 'scroll-margin))))

;;; bimove-tests.el ends here
