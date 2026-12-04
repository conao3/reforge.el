;;; reforge-tests.el --- Test definitions for reforge  -*- lexical-binding: t; -*-

;; Copyright (C) 2019  Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; URL: https://github.com/conao3/reforge.el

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

;; Test definitions for `reforge'.


;;; Code:

(require 'cl-lib)
(require 'cort)
(require 'reforge)

(reforge-init)

(cort-deftest reforge-init/magit-mode-map
  '((:equal 'reforge-dispatch
            (lookup-key magit-mode-map (kbd "\\")))))

(cort-deftest reforge-init/magit-dispatch
  '((:equal 'reforge-dispatch
            (plist-get (cdr (transient-get-suffix 'magit-dispatch "\\")) :command))
    (:equal 'magit-worktree
            (plist-get (cdr (transient-get-suffix 'magit-dispatch "Z")) :command))))

(cort-deftest reforge-init/twice
  '((:equal (copy-tree (get 'magit-dispatch 'transient--layout) t)
            (progn
              (reforge-init)
              (get 'magit-dispatch 'transient--layout)))))

(cort-deftest reforge-dispatch/suffix
  '((:equal 'reforge-forge-dispatch
            (plist-get (cdr (transient-get-suffix 'reforge-dispatch "\\")) :command))))

(cort-deftest reforge-forge-dispatch/suffix
  '((:equal 'reforge-forge-github-list-repositories
            (plist-get (cdr (transient-get-suffix 'reforge-forge-dispatch "h r")) :command))))

(defconst reforge-tests--repositories-json
  (concat "[[{\"full_name\":\"demo/alpha\",\"private\":false,"
          "\"language\":null,\"description\":\"First line\\nSecond line\","
          "\"default_branch\":\"main\",\"stargazers_count\":0}],"
          "[{\"full_name\":\"demo/beta\",\"private\":true}]]"))

(defun reforge-tests--with-gh (json status function)
  "Call FUNCTION with GitHub CLI returning JSON and STATUS."
  (cl-letf (((symbol-function 'executable-find)
             (lambda (name) (and (equal name "gh") "/fake/gh")))
            ((symbol-function 'call-process)
             (lambda (program infile destination display &rest args)
               (unless (equal (list program infile (car destination) display args)
                              '("/fake/gh" nil t nil
                                ("api" "--hostname" "github.com"
                                 "--paginate" "--slurp"
                                 "user/repos?affiliation=owner&per_page=100")))
                 (error "Unexpected GitHub CLI invocation"))
               (insert json)
               (with-temp-file (cadr destination)
                 (insert "fixture stderr\n"))
               status)))
    (funcall function)))

(defun reforge-tests--error (json status)
  "Return the user-facing error for GitHub CLI JSON and STATUS."
  (condition-case err
      (reforge-tests--with-gh json status
                              #'reforge-forge-github--fetch-repositories)
    (user-error (cadr err))))

(cort-deftest reforge-github/api
  '((:equal '("demo/alpha" "demo/beta")
            (mapcar (lambda (repo) (alist-get 'full_name repo))
                    (reforge-tests--with-gh
                     reforge-tests--repositories-json 0
                     #'reforge-forge-github--fetch-repositories)))
    (:equal nil
            (reforge-tests--with-gh "[[]]" 0
                                    #'reforge-forge-github--fetch-repositories))
    (:equal "GitHub CLI failed: fixture stderr"
            (reforge-tests--error "[]" 1))
    (:equal "GitHub CLI returned invalid JSON"
            (reforge-tests--error "not JSON" 0))
    (:equal "GitHub CLI returned an invalid repository list"
            (reforge-tests--error "[[{}]]" 0))
    (:equal "Install GitHub CLI (gh) to list repositories"
            (cl-letf (((symbol-function 'executable-find) #'ignore))
              (condition-case err
                  (reforge-forge-github--fetch-repositories)
                (user-error (cadr err)))))))

(defun reforge-tests--browse-repositories ()
  "Exercise the repository list and detail commands with fixture data."
  (save-window-excursion
    (unwind-protect
        (reforge-tests--with-gh
         reforge-tests--repositories-json 0
         (lambda ()
           (reforge-forge-github-list-repositories)
           (let ((list-buffer (current-buffer)))
             (unless (and (derived-mode-p 'reforge-forge-github-list-mode)
                          buffer-read-only
                          (equal (tabulated-list-get-id) "demo/alpha")
                          (string-match-p "First line Second line"
                                          (buffer-string)))
               (error "Repository list was not displayed"))
             (call-interactively (lookup-key (current-local-map) (kbd "RET")))
             (unless (and (derived-mode-p 'reforge-forge-github-detail-mode)
                          buffer-read-only
                          (not (buffer-modified-p))
                          (string-match-p "Stars: +0" (buffer-string))
                          (string-match-p "First line\nSecond line"
                                          (buffer-string)))
               (error "Repository details were not displayed"))
             (quit-window)
             (unless (eq list-buffer (current-buffer))
               (error "Quitting details did not return to the list"))
             (reforge-tests--with-gh "[[]]" 1
                                     (lambda ()
                                       (ignore-error user-error
                                         (revert-buffer))))
             (unless (equal (tabulated-list-get-id) "demo/alpha")
               (error "Failed refresh discarded the previous list"))
             (kill-buffer list-buffer)
             (reforge-forge-github-list-repositories)
             (list (buffer-live-p list-buffer) (tabulated-list-get-id)))))
      (dolist (name '("*Reforge - GitHub*" "*Reforge - GitHub Repository*"))
        (when (get-buffer name)
          (kill-buffer name))))))

(cort-deftest reforge-github/browse
  '((:equal '(nil "demo/alpha") (reforge-tests--browse-repositories))))

;;; reforge-tests.el ends here
