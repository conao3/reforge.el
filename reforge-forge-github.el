;;; reforge-forge-github.el --- Reforge GitHub module  -*- lexical-binding: t; -*-

;; Copyright (C) 2020 Naoya Yamashita

;; Author: Naoya Yamashita <conao3@gmail.com>
;; Keywords: convenience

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

;; Reforge GitHub module.

;;; Code:

(require 'cl-lib)
(require 'json)
(require 'subr-x)
(require 'tabulated-list)

(defvar-local reforge-forge-github--repositories nil
  "Repository records for the current list buffer.")

(defun reforge-forge-github--fetch-repositories ()
  "Fetch repositories owned by the authenticated GitHub user."
  (let ((gh (executable-find "gh"))
        (default-directory temporary-file-directory))
    (unless gh
      (user-error "Install GitHub CLI (gh) to list repositories"))
    (with-temp-buffer
      (let ((stderr (make-temp-file "reforge-gh-")))
        (unwind-protect
            (let ((coding-system-for-read 'utf-8-unix)
                  (process-environment (cons "GH_PROMPT_DISABLED=1"
                                             process-environment)))
              (unless (equal 0 (call-process
                                gh nil (list t stderr) nil "api"
                                "--hostname" "github.com" "--paginate" "--slurp"
                                "user/repos?affiliation=owner&per_page=100"))
                (erase-buffer)
                (insert-file-contents stderr)
                (user-error "GitHub CLI failed%s"
                            (if (string-blank-p (buffer-string))
                                ""
                              (concat ": " (string-trim (buffer-string)))))))
          (delete-file stderr)))
      (goto-char (point-min))
      (let ((pages
             (condition-case nil
                 (json-parse-buffer :object-type 'alist :null-object nil
                                    :false-object nil)
               (json-error
                (user-error "GitHub CLI returned invalid JSON")))))
        (unless (and (vectorp pages)
                     (cl-every
                      (lambda (page)
                        (and (vectorp page)
                             (cl-every
                              (lambda (repo)
                                (and (listp repo)
                                     (stringp (alist-get 'full_name repo))))
                              page)))
                      pages))
          (user-error "GitHub CLI returned an invalid repository list"))
        (cl-loop for page across pages append (append page nil))))))

(defun reforge-forge-github--refresh ()
  "Fetch new entries for the current repository list."
  (let ((repositories (reforge-forge-github--fetch-repositories)))
    (setq tabulated-list-entries
          (mapcar (lambda (repo)
                    (let ((name (alist-get 'full_name repo)))
                      (list name
                            (vector name
                                    (if (alist-get 'private repo)
                                        "Private" "Public")
                                    (or (alist-get 'language repo) "")
                                    (string-clean-whitespace
                                     (or (alist-get 'description repo) ""))))))
                  repositories)
          reforge-forge-github--repositories repositories)))

(define-derived-mode reforge-forge-github-detail-mode special-mode
  "Reforge Repository"
  "Major mode for viewing a GitHub repository's details."
  (visual-line-mode 1))

(defun reforge-forge-github-show-repository ()
  "Show details for the repository at point."
  (interactive)
  (let* ((name (tabulated-list-get-id))
         (repo (cl-find name reforge-forge-github--repositories
                        :key (lambda (entry) (alist-get 'full_name entry))
                        :test #'equal)))
    (unless repo
      (user-error "No repository on this line"))
    (let ((buffer (get-buffer-create "*Reforge - GitHub Repository*")))
      (with-current-buffer buffer
        (reforge-forge-github-detail-mode)
        (let ((inhibit-read-only t))
          (erase-buffer)
          (insert (propertize name 'face 'bold) "\n\n")
          (insert (format "Visibility:     %s\n"
                          (if (alist-get 'private repo) "Private" "Public")))
          (dolist (field '((html_url . "URL:            ")
                           (default_branch . "Default branch: ")
                           (language . "Language:       ")
                           (stargazers_count . "Stars:          ")))
            (let ((value (alist-get (car field) repo)))
              (when value
                (insert (cdr field) (format "%s\n" value)))))
          (when-let* ((description (alist-get 'description repo)))
            (insert "\n" description "\n")))
        (goto-char (point-min))
        (set-buffer-modified-p nil))
      (pop-to-buffer-same-window buffer))))

(define-derived-mode reforge-forge-github-list-mode tabulated-list-mode
  "Reforge Repositories"
  "Major mode for browsing GitHub repositories.
Use \[reforge-forge-github-show-repository] to view details."
  (setq tabulated-list-format
        [("Repository" 32 t) ("Visibility" 10 t) ("Language" 14 t)
         ("Description" 0 nil)])
  (setq tabulated-list-sort-key '("Repository" . nil))
  (add-hook 'tabulated-list-revert-hook #'reforge-forge-github--refresh nil t)
  (tabulated-list-init-header))

(define-key reforge-forge-github-list-mode-map (kbd "RET")
            #'reforge-forge-github-show-repository)

(defun reforge-forge-github-buffer ()
  "Return the live buffer for the GitHub repository list."
  (get-buffer-create "*Reforge - GitHub*"))

(defun reforge-forge-github-list-repositories ()
  "List repositories owned by the authenticated GitHub user."
  (interactive)
  (let ((buffer (reforge-forge-github-buffer)))
    (with-current-buffer buffer
      (unless (derived-mode-p 'reforge-forge-github-list-mode)
        (reforge-forge-github-list-mode))
      (tabulated-list-revert))
    (pop-to-buffer-same-window buffer)))

(provide 'reforge-forge-github)
;;; reforge-forge-github.el ends here
