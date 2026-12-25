;;; bimove.el --- Move point using binary search  -*- lexical-binding: t; -*-

;; Copyright (C) 2024  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; Version: 0.0.1
;; Keywords: convenience
;; Package-Requires: ((emacs "30.1"))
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

;; Move point across the visible rows of the selected window by halving
;; the search range.  Enable `bimove-mode' to start a search.


;;; Code:

(defgroup bimove nil
  "Move point using binary search."
  :group 'convenience
  :link '(url-link :tag "GitHub" "https://github.com/conao3/bimove.el"))

(defface bimove-high-face
  '((t :background "#BADFDB" :extend t))
  "Face for high range."
  :group 'bimove)

(defface bimove-mid-face
  '((t :background "#FCF9EA" :extend t))
  "Face for mid line."
  :group 'bimove)

(defface bimove-low-face
  '((t :background "#FFA4A4" :extend t))
  "Face for low range."
  :group 'bimove)

(defcustom bimove-push-mark-on-confirm nil
  "Whether confirming a Bimove jump sets the mark at the starting point.
The mark is not activated.  This has no effect on canceling the search,
or if the jump would leave point at its starting position."
  :type 'boolean
  :group 'bimove)

(defvar bimove--active-buffers nil)
(defvar-local bimove--window nil)
(defvar-local bimove--bounds nil)
(defvar-local bimove--viewport nil)
(defvar-local bimove--origin nil)
(defvar-local bimove--rows nil)
(defvar-local bimove--high nil)
(defvar-local bimove--mid nil)
(defvar-local bimove--low nil)
(defvar-local bimove--overlays nil)
(defvar-local bimove--saved-settings nil)

(defun bimove--add-overlay (beg end face)
  "Highlight BEG through END with FACE in the search window."
  (let ((overlay (make-overlay beg end)))
    (push overlay bimove--overlays)
    (overlay-put overlay 'bimove t)
    (overlay-put overlay 'window bimove--window)
    (if (= beg end)
        (overlay-put overlay 'after-string (propertize " " 'face face))
      (overlay-put overlay 'face face))))

(defun bimove--remove-highlight ()
  "Delete the overlays created by this search."
  (mapc #'delete-overlay bimove--overlays)
  (setq bimove--overlays nil))

(defun bimove--show-midpoint ()
  "Move point to the midpoint and highlight the remaining rows."
  (bimove--remove-highlight)
  (setq bimove--mid (/ (+ bimove--high bimove--low) 2))
  (let ((mid (aref bimove--rows bimove--mid))
        (after-mid (aref bimove--rows (1+ bimove--mid))))
    (when (< bimove--high bimove--mid)
      (bimove--add-overlay (aref bimove--rows bimove--high) mid 'bimove-high-face))
    (bimove--add-overlay mid after-mid 'bimove-mid-face)
    (when (< bimove--mid bimove--low)
      (bimove--add-overlay after-mid (aref bimove--rows (1+ bimove--low))
                          'bimove-low-face))
    (goto-char mid)))

(defun bimove--row-target (start end)
  "Return the first non-invisible position between START and END.
Return END if the whole interval is invisible."
  (while (and (< start end) (invisible-p start))
    (setq start (next-char-property-change start end)))
  start)

(defun bimove--visible-rows (window)
  "Return the visible row targets in WINDOW, followed by their end."
  (save-excursion
    (let* ((start (window-start window))
           ;; A restriction can precede redisplay's update of these positions.
           (end (max start (min (point-max) (or (window-end window t) start))))
           rows done)
      (goto-char start)
      (while (not done)
        (let* ((from (point))
               (moved (= (vertical-motion 1 window) 1))
               (next (point))
               (advanced (and moved (> next from)))
               (limit (if advanced (min next end) end))
               (target (bimove--row-target from limit)))
          ;; A folded prefix can share a screen row with visible text.  Use
          ;; its visible position instead of placing point within the fold.
          (when (or (< target limit) (= from end))
            (push target rows))
          (setq done
                (not (and advanced
                          (or (< next end)
                              (and (= next end (point-max))
                                   (pos-visible-in-window-p next window t))))))))
      ;; No visible text still leaves an empty row at the end.
      (vconcat (nreverse (cons end (or rows (list end))))))))

(defun bimove--viewport (window)
  "Return the display geometry of WINDOW.
Omit horizontal scrolling, which redisplay adjusts to keep point visible
and which `bimove--ready-p' covers if it changes the rows."
  (list (window-start window)
        (window-body-width window t)
        (window-body-height window t)
        (window-vscroll window t)))

(defun bimove--setup ()
  "Start a search over the visible rows of the selected window."
  (let ((window (selected-window)))
    (unless (<= (point-min) (window-start window) (point-max))
      (set-window-start window (point-min)))
    (setq bimove--window window
          bimove--bounds (cons (point-min) (point-max))
          bimove--viewport (bimove--viewport window)
          bimove--origin (point)
          bimove--rows (bimove--visible-rows window)
          ;; Jumping to a row inside the margin would scroll the window and
          ;; end the search.
          bimove--saved-settings (buffer-local-set-state scroll-margin 0))
    (bimove--reset-range)
    (add-hook 'before-change-functions #'bimove--before-change nil t)
    (add-hook 'change-major-mode-hook #'bimove--end nil t)
    (add-hook 'kill-buffer-hook #'bimove--end nil t)
    (add-hook 'pre-redisplay-functions #'bimove--validate-search nil t)
    (push (current-buffer) bimove--active-buffers)
    (add-hook 'window-state-change-functions #'bimove--validate-windows)
    (bimove--show-midpoint)))

(defun bimove--teardown ()
  "Clear the current search and its overlays."
  (remove-hook 'before-change-functions #'bimove--before-change t)
  (remove-hook 'change-major-mode-hook #'bimove--end t)
  (remove-hook 'kill-buffer-hook #'bimove--end t)
  (remove-hook 'pre-redisplay-functions #'bimove--validate-search t)
  (bimove--forget-search (current-buffer))
  (bimove--remove-highlight)
  (buffer-local-restore-state bimove--saved-settings)
  (setq bimove--saved-settings nil
        bimove--window nil
        bimove--bounds nil
        bimove--viewport nil
        bimove--origin nil
        bimove--rows nil
        bimove--high nil
        bimove--mid nil
        bimove--low nil))

(defun bimove--before-change (_beg _end)
  "End the current search before its buffer is edited."
  (bimove--end))

(defun bimove--end ()
  "End the search without recording the starting position."
  (bimove-mode -1))

(defun bimove--origin-valid-p ()
  "Return non-nil if the search window and buffer bounds still apply."
  (and (window-live-p bimove--window)
       (eq (window-buffer bimove--window) (current-buffer))
       (= (point-min) (car bimove--bounds))
       (= (point-max) (cdr bimove--bounds))))

(defun bimove--validate-search (&optional _window)
  "Keep a valid search active and end an invalid one."
  (if (and (bimove--origin-valid-p)
           (equal bimove--viewport (bimove--viewport bimove--window)))
      t
    (bimove--end)
    nil))

(defun bimove--forget-search (buffer)
  "Remove BUFFER from the list of active buffers."
  (setq bimove--active-buffers (delq buffer bimove--active-buffers))
  (unless bimove--active-buffers
    (remove-hook 'window-state-change-functions #'bimove--validate-windows)))

(defun bimove--validate-windows (_frame)
  "Validate each active search after a window state change."
  (dolist (buffer bimove--active-buffers)
    (if (buffer-live-p buffer)
        (with-current-buffer buffer
          (bimove--validate-search))
      (bimove--forget-search buffer))))

(defun bimove--ready-p ()
  "Return non-nil if the selected window still has the search rows."
  (unless bimove--window
    (user-error "No active Bimove search"))
  (when (bimove--validate-search)
    (unless (eq bimove--window (selected-window))
      (user-error "Select the window where the Bimove search started"))
    ;; Folding overlays and display settings can change without changing
    ;; either the buffer's restriction or the window's geometry.
    (if (equal bimove--rows (bimove--visible-rows bimove--window))
        t
      (bimove--end)
      nil)))

(defun bimove--move (down)
  "Narrow the range below the midpoint if DOWN, or above it otherwise."
  (when (bimove--ready-p)
    (cond
     ((and down (< bimove--mid bimove--low))
      (setq bimove--high (1+ bimove--mid))
      (bimove--show-midpoint))
     ((and (not down) (< bimove--high bimove--mid))
      (setq bimove--low (1- bimove--mid))
      (bimove--show-midpoint)))))

(defun bimove--reset-range ()
  "Restore the bounds of the original search range."
  (setq bimove--high 0
        bimove--low (- (length bimove--rows) 2)))

(defun bimove-reset ()
  "Restore the original search range and jump to its midpoint."
  (interactive)
  (when (bimove--ready-p)
    (bimove--reset-range)
    (bimove--show-midpoint)))

(defun bimove-high ()
  "Narrow the search to the rows above point."
  (interactive)
  (bimove--move nil))

(defun bimove-low ()
  "Narrow the search to the rows below point."
  (interactive)
  (bimove--move t))

(defun bimove-quit ()
  "End the search and keep point at its current position.
Set the mark at the starting point if `bimove-push-mark-on-confirm' is
non-nil and point has moved in the original window."
  (interactive)
  (when (and bimove-push-mark-on-confirm
             (eq bimove--window (selected-window))
             (bimove--origin-valid-p)
             (/= (point) bimove--origin))
    (push-mark bimove--origin t)
    (deactivate-mark t))
  (bimove--end))

(defun bimove-cancel ()
  "End the search and restore point in the window where it started."
  (interactive)
  (when (bimove--origin-valid-p)
    (set-window-point bimove--window bimove--origin))
  (bimove--end))

(defun bimove--window-command (command)
  "Enable COMMAND only in the window that started the search."
  (when (eq bimove--window (selected-window))
    command))

(defvar bimove-mode-map
  (let ((map (make-sparse-keymap)))
    (dolist (entry '(("p" . bimove-high)
                     ("n" . bimove-low)
                     ("r" . bimove-reset)
                     ("q" . bimove-quit)
                     ("RET" . bimove-quit)
                     ("C-g" . bimove-cancel)))
      (keymap-set map (car entry)
                  (list 'menu-item "" (cdr entry)
                        :filter #'bimove--window-command)))
    map)
  "Keymap for `bimove-mode'.")

;;;###autoload
(define-minor-mode bimove-mode
  "Navigate the visible screen rows of the selected window.
Use \\[bimove-high] and \\[bimove-low] to narrow the search.
Use \\[bimove-reset] to restore the original range.
Use \\[bimove-quit] to keep point, or \\[bimove-cancel] to restore it."
  :init-value nil
  :lighter " Bimove"
  :keymap bimove-mode-map
  (if bimove-mode
      (unless bimove--window
        (let ((started nil))
          (unwind-protect
              (progn
                (bimove--setup)
                (setq started t))
            (unless started
              (bimove-mode -1)))))
    (bimove--teardown)))

(provide 'bimove)

;;; bimove.el ends here
