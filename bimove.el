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

;; Move point using binary search.


;;; Code:

(defgroup bimove nil
  "Move point using binary search."
  :group 'convenience
  :link '(url-link :tag "Github" "https://github.com/conao3/bimove.el"))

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

(defvar bimove--active-buffers nil)
(defvar-local bimove--window nil)
(defvar-local bimove--bounds nil)
(defvar-local bimove--origin nil)
(defvar-local bimove--rows nil)
(defvar-local bimove--high nil)
(defvar-local bimove--mid nil)
(defvar-local bimove--low nil)
(defvar-local bimove--overlays nil)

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

(defun bimove--visible-rows (window end)
  "Return the visible row starts in WINDOW, followed by END."
  (save-excursion
    (goto-char (window-start window))
    (let ((rows (list (point))))
      (while (and (= (vertical-motion 1 window) 1)
                  (> (point) (car rows))
                  (or (< (point) end)
                      (and (= (point) end (point-max))
                           (pos-visible-in-window-p (point) window t))))
        (push (point) rows))
      (vconcat (nreverse (cons end rows))))))

(defun bimove--setup ()
  "Start a search over the visible rows of the selected window."
  (let* ((window (selected-window))
         (end (window-end window t))
         (rows (bimove--visible-rows window end)))
    (setq bimove--window window
          bimove--bounds (cons (point-min) (point-max))
          bimove--origin (point)
          bimove--rows rows
          bimove--high 0
          bimove--low (- (length rows) 2))
    (add-hook 'before-change-functions #'bimove--before-change nil t)
    (add-hook 'change-major-mode-hook #'bimove-quit nil t)
    (add-hook 'kill-buffer-hook #'bimove-quit nil t)
    (add-hook 'pre-redisplay-functions #'bimove--validate-search nil t)
    (push (current-buffer) bimove--active-buffers)
    (add-hook 'window-state-change-functions #'bimove--validate-windows)
    (bimove--show-midpoint)))

(defun bimove--teardown ()
  "Clear the current search and its overlays."
  (remove-hook 'before-change-functions #'bimove--before-change t)
  (remove-hook 'change-major-mode-hook #'bimove-quit t)
  (remove-hook 'kill-buffer-hook #'bimove-quit t)
  (remove-hook 'pre-redisplay-functions #'bimove--validate-search t)
  (bimove--forget-search (current-buffer))
  (bimove--remove-highlight)
  (setq bimove--window nil
        bimove--bounds nil
        bimove--origin nil
        bimove--rows nil
        bimove--high nil
        bimove--mid nil
        bimove--low nil))

(defun bimove--before-change (_beg _end)
  "End the current search before its buffer is edited."
  (bimove-mode -1))

(defun bimove--search-valid-p ()
  "Return non-nil if the search window and buffer bounds still apply."
  (and (window-live-p bimove--window)
       (eq (window-buffer bimove--window) (current-buffer))
       (= (point-min) (car bimove--bounds))
       (= (point-max) (cdr bimove--bounds))))

(defun bimove--validate-search (&optional _window)
  "Keep a valid search active and end an invalid one."
  (if (bimove--search-valid-p)
      t
    (bimove-quit)
    nil))

(defun bimove--forget-search (buffer)
  "Stop tracking searches in BUFFER."
  (setq bimove--active-buffers (delq buffer bimove--active-buffers))
  (unless bimove--active-buffers
    (remove-hook 'window-state-change-functions #'bimove--validate-windows)))

(defun bimove--validate-windows (_frame)
  "Check active searches after a window state change."
  (dolist (buffer bimove--active-buffers)
    (if (buffer-live-p buffer)
        (with-current-buffer buffer
          (bimove--validate-search))
      (bimove--forget-search buffer))))

(defun bimove--move (down)
  "Narrow the range below the midpoint if DOWN, or above it otherwise."
  (unless bimove--window
    (user-error "No active Bimove search"))
  (when (bimove--validate-search)
    (unless (eq bimove--window (selected-window))
      (user-error "Select the window where the Bimove search started"))
    (cond
     ((and down (< bimove--mid bimove--low))
      (setq bimove--high (1+ bimove--mid))
      (bimove--show-midpoint))
     ((and (not down) (< bimove--high bimove--mid))
      (setq bimove--low (1- bimove--mid))
      (bimove--show-midpoint)))))

(defun bimove-high ()
  "Narrow the search to the rows above point."
  (interactive)
  (bimove--move nil))

(defun bimove-low ()
  "Narrow the search to the rows below point."
  (interactive)
  (bimove--move t))

(defun bimove-quit ()
  "End the search and keep point at its current position."
  (interactive)
  (bimove-mode -1))

(defun bimove-cancel ()
  "End the search and restore point in the window where it started."
  (interactive)
  (when (bimove--search-valid-p)
    (set-window-point bimove--window bimove--origin))
  (bimove-quit))

(defvar bimove-mode-map
  (let ((map (make-sparse-keymap)))
    (set-keymap-parent map special-mode-map)
    (keymap-unset map "<")
    (keymap-unset map ">")
    (keymap-unset map "DEL")
    (keymap-unset map "SPC")
    (keymap-unset map "S-SPC")
    (keymap-set map "p" #'bimove-high)
    (keymap-set map "n" #'bimove-low)
    (keymap-set map "q" #'bimove-quit)
    (keymap-set map "RET" #'bimove-quit)
    (keymap-set map "C-g" #'bimove-cancel)
    map)
  "Keymap for `bimove-mode'.")

;;;###autoload
(define-minor-mode bimove-mode
  "Navigate the visible screen rows of the selected window.
Use \[bimove-high] and \[bimove-low] to narrow the search.
Use \[bimove-quit] to keep point, or \[bimove-cancel] to restore it."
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
