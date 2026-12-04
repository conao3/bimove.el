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
(require 'cort)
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

(cort-deftest bimove-two-rows
  '((:equal
     (bimove-test-with-buffer "first\nsecond"
       (bimove-mode 1)
       (let ((start (line-number-at-pos)))
         (bimove-low)
         (list start (line-number-at-pos) (length (bimove-test-overlays)))))
     '(1 2 1))))

(cort-deftest bimove-moves-up
  '((:equal
     (bimove-test-with-buffer "one\ntwo\nthree\nfour\nfive"
       (bimove-mode 1)
       (let ((start (line-number-at-pos)))
         (bimove-high)
         (list start (line-number-at-pos))))
     '(3 1))))

(cort-deftest bimove-confirms
  '((:equal
     (bimove-test-with-buffer "日本語\n最後"
       (bimove-mode 1)
       (execute-kbd-macro (kbd "n RET"))
       (list (line-number-at-pos) bimove-mode (bimove-test-overlays)))
     '(2 nil nil))))

(cort-deftest bimove-cancels
  '((:equal
     (bimove-test-with-buffer "日本語\n最後"
       (forward-char 2)
       (let ((other (make-overlay (point-min) (point))))
         (bimove-mode 1)
         (condition-case nil
             (execute-kbd-macro (kbd "n C-g"))
           (quit nil))
         (list (current-column) bimove-mode (bimove-test-overlays)
               (eq (overlay-buffer other) (current-buffer)))))
     '(4 nil nil t))))

(cort-deftest bimove-overlays-belong-to-origin-window
  '((:equal
     (bimove-test-with-buffer "日本語\n中間\n最後"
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

(cort-deftest bimove-wrapped-row
  '((:equal
     (bimove-test-with-buffer (make-string (window-body-width) ?日)
       (let ((continuation (save-excursion (vertical-motion 1) (point))))
         (bimove-mode 1)
         (unless (= (point) continuation)
           (bimove-low))
         (list (= (point) continuation) (> (current-column) 0)
               (= (line-number-at-pos) 1))))
     '(t t t))))

(cort-deftest bimove-visible-continuation
  '((:equal
     (bimove-test-with-buffer (make-string (* 2 (window-body-width)) ?日)
       (vertical-motion 1)
       (set-window-start (selected-window) (point))
       (let ((start (point)))
         (bimove-mode 1)
         (list (> start (point-min))
               (seq-every-p (lambda (overlay) (>= (overlay-start overlay) start))
                            (bimove-test-overlays)))))
     '(t t))))

(cort-deftest bimove-final-empty-row
  '((:equal
     (bimove-test-with-buffer "first\n"
       (cl-letf (((symbol-function 'pos-visible-in-window-p)
                  (lambda (pos &rest _args) (= pos (point-max)))))
         (bimove-mode 1))
       (bimove-low)
       (let ((overlays (bimove-test-overlays)))
         (list (= (point) (point-max))
               (length overlays)
               (stringp (overlay-get (car overlays) 'after-string)))))
     '(t 1 t))))

(cort-deftest bimove-empty-buffer
  '((:equal
     (bimove-test-with-buffer ""
       (bimove-mode 1)
       (let ((active (length (bimove-test-overlays))))
         (bimove-quit)
         (list active bimove-mode (bimove-test-overlays))))
     '(1 nil nil))))

(cort-deftest bimove-edit-clears-search
  '((:equal
     (bimove-test-with-buffer "first\nsecond"
       (bimove-mode 1)
       (insert "new ")
       (list bimove-mode (bimove-test-overlays)))
     '(nil nil))))

(cort-deftest bimove-major-mode-change-clears-search
  '((:equal
     (bimove-test-with-buffer "first\nsecond"
       (bimove-mode 1)
       (text-mode)
       (list bimove-mode (bimove-test-overlays)))
     '(nil nil))))

(cort-deftest bimove-deleting-origin-window-clears-search
  '((:equal
     (bimove-test-with-buffer "first\nsecond\nthird"
       (let ((owner (selected-window))
             (other (split-window-right)))
         (bimove-mode 1)
         (select-window other)
         (delete-window owner)
         (run-hook-with-args 'window-state-change-functions (selected-frame))
         (list bimove-mode (bimove-test-overlays))))
     '(nil nil))))

(cort-deftest bimove-replacing-origin-buffer-clears-search
  '((:equal
     (bimove-test-with-buffer "first\nsecond\nthird"
       (let ((buffer (current-buffer)))
         (bimove-mode 1)
         (with-temp-buffer
           (switch-to-buffer (current-buffer))
           (run-hook-with-args 'window-state-change-functions (selected-frame)))
         (with-current-buffer buffer
           (list bimove-mode (bimove-test-overlays)))))
     '(nil nil))))

(cort-deftest bimove-narrowing-clears-search
  '((:equal
     (bimove-test-with-buffer "first\nsecond\nthird"
       (bimove-mode 1)
       (narrow-to-region 1 7)
       (run-hook-with-args 'pre-redisplay-functions (selected-window))
       (save-restriction
         (widen)
         (list bimove-mode (bimove-test-overlays))))
     '(nil nil))))

(cort-deftest bimove-widening-clears-search-before-moving
  '((:equal
     (bimove-test-with-buffer "first\nsecond\nthird"
       (narrow-to-region 1 14)
       (bimove-mode 1)
       (widen)
       (let ((position (point)))
         (bimove-low)
         (list (= (point) position) bimove-mode (bimove-test-overlays))))
     '(t nil nil))))

;;; bimove-tests.el ends here
