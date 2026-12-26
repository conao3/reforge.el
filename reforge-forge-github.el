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

(defvar-local reforge-forge-github--visibility 'all
  "Visibility filter for the current list buffer.")

(defvar-local reforge-forge-github--detail-repository nil
  "Repository record for the current detail buffer.")

(defun reforge-forge-github--text-field (field repo)
  "Return FIELD of REPO if it is a string."
  (let ((value (alist-get field repo)))
    (and (stringp value) value)))

(defun reforge-forge-github--valid-repository-p (repo)
  "Return non-nil if REPO has a usable name and a boolean visibility flag."
  (when (listp repo)
    (let ((name (reforge-forge-github--text-field 'full_name repo)))
      (and name
           (not (string-blank-p name))
           (not (string-match-p "[[:cntrl:]]" name))
           (booleanp (alist-get 'private repo :null))))))

(defun reforge-forge-github--parse-repositories ()
  "Read and validate all repository pages from the current buffer."
  (goto-char (point-min))
  (let ((pages
         (condition-case nil
             (prog1 (json-parse-buffer :object-type 'alist :null-object :null
                                       :false-object nil)
               (skip-chars-forward " \t\r\n")
               (unless (eobp)
                 (user-error "GitHub CLI returned invalid JSON")))
           (json-error
            (user-error "GitHub CLI returned invalid JSON")))))
    (unless (and (vectorp pages)
                 (cl-every
                  (lambda (page)
                    (and (vectorp page)
                         (cl-every #'reforge-forge-github--valid-repository-p
                                   page)))
                  pages))
      (user-error "GitHub CLI returned an invalid repository list"))
    (cl-loop for page across pages append (append page nil))))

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
      (reforge-forge-github--parse-repositories))))

(defun reforge-forge-github--visibility-label (repo)
  "Return the visibility label for REPO."
  (if (alist-get 'private repo) "Private" "Public"))

(defun reforge-forge-github--list-entries (repositories)
  "Build display rows for REPOSITORIES using the current visibility filter."
  (cl-loop for repo in repositories
           for name = (alist-get 'full_name repo)
           for private = (alist-get 'private repo)
           when (pcase reforge-forge-github--visibility
                  ('private private)
                  ('public (not private))
                  (_ t))
           collect
           (list name
                 (vector name
                         (reforge-forge-github--visibility-label repo)
                         (string-clean-whitespace
                          (or (reforge-forge-github--text-field 'language repo)
                              ""))
                         (string-clean-whitespace
                          (or (reforge-forge-github--text-field 'description
                                                                repo)
                              ""))))))

(defun reforge-forge-github--refresh ()
  "Fetch new entries for the current repository list."
  (let ((repositories (reforge-forge-github--fetch-repositories)))
    (setq tabulated-list-entries
          (reforge-forge-github--list-entries repositories)
          reforge-forge-github--repositories repositories)))

(defun reforge-forge-github-filter-visibility (visibility)
  "Show repositories matching VISIBILITY, one of all, public, or private.
This filters the current list without fetching it again."
  (interactive
   (list (intern (downcase
                  (completing-read "Show repositories: "
                                   '("All" "Public" "Private")
                                   nil t nil nil "All")))))
  (unless (derived-mode-p 'reforge-forge-github-list-mode)
    (user-error "Open the repository list first"))
  (unless (memq visibility '(public private all))
    (user-error "Choose all, public, or private repositories"))
  (setq reforge-forge-github--visibility visibility
        mode-line-process (unless (eq visibility 'all)
                            (format " [%s]" (capitalize (symbol-name visibility))))
        tabulated-list-entries
        (reforge-forge-github--list-entries reforge-forge-github--repositories))
  (tabulated-list-print t)
  (force-mode-line-update))

(defun reforge-forge-github--repository-at-point ()
  "Return the repository on the list row at point."
  (let ((name (tabulated-list-get-id)))
    (or (and name
             (cl-find name reforge-forge-github--repositories
                      :key (lambda (entry) (alist-get 'full_name entry))
                      :test #'equal))
        (user-error "No repository on this line"))))

(defun reforge-forge-github-copy-url ()
  "Copy the current repository's GitHub URL to the kill ring."
  (interactive)
  (let* ((repo (cond
                ((derived-mode-p 'reforge-forge-github-list-mode)
                 (reforge-forge-github--repository-at-point))
                ((derived-mode-p 'reforge-forge-github-detail-mode)
                 reforge-forge-github--detail-repository)
                (t (user-error "Open the repository list or details first"))))
         (url (reforge-forge-github--text-field 'html_url repo)))
    (unless (and url
                 (not (string-blank-p url))
                 (not (string-match-p "[[:cntrl:]]" url)))
      (user-error "This repository has no usable GitHub URL"))
    (kill-new url)
    (message "Copied GitHub repository URL")))

(define-derived-mode reforge-forge-github-detail-mode special-mode
  "Reforge Repository"
  "Major mode for viewing a GitHub repository's details.
Use \\[reforge-forge-github-copy-url] to copy the repository URL."
  (visual-line-mode 1))

(define-key reforge-forge-github-detail-mode-map (kbd "w")
            #'reforge-forge-github-copy-url)

(defun reforge-forge-github-show-repository ()
  "Show details for the repository at point."
  (interactive)
  (let* ((repo (reforge-forge-github--repository-at-point))
         (name (alist-get 'full_name repo))
         (buffer (get-buffer-create "*Reforge - GitHub Repository*")))
    (with-current-buffer buffer
      (reforge-forge-github-detail-mode)
      (setq reforge-forge-github--detail-repository repo)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert (propertize name 'face 'bold) "\n\n")
        (insert "Visibility:     " (reforge-forge-github--visibility-label repo)
                "\n")
        (dolist (field '((html_url . "URL:            ")
                         (default_branch . "Default branch: ")
                         (language . "Language:       ")))
          (when-let* ((value (reforge-forge-github--text-field (car field) repo)))
            (insert (cdr field) value "\n")))
        (let ((stars (alist-get 'stargazers_count repo)))
          (when (natnump stars)
            (insert (format "Stars:          %d\n" stars))))
        (when-let* ((description (reforge-forge-github--text-field 'description
                                                                   repo)))
          (insert "\n" description "\n")))
      (goto-char (point-min))
      (set-buffer-modified-p nil))
    (pop-to-buffer-same-window buffer)))

(define-derived-mode reforge-forge-github-list-mode tabulated-list-mode
  "Reforge Repositories"
  "Major mode for browsing GitHub repositories.
Use \\[reforge-forge-github-show-repository] to view details,
\\[reforge-forge-github-filter-visibility] to filter by visibility,
or \\[reforge-forge-github-copy-url] to copy a repository URL."
  (setq tabulated-list-format
        [("Repository" 32 t) ("Visibility" 10 t) ("Language" 14 t)
         ("Description" 0 nil)])
  (setq tabulated-list-sort-key '("Repository" . nil))
  (add-hook 'tabulated-list-revert-hook #'reforge-forge-github--refresh nil t)
  (tabulated-list-init-header))

(define-key reforge-forge-github-list-mode-map (kbd "RET")
            #'reforge-forge-github-show-repository)
(define-key reforge-forge-github-list-mode-map (kbd "v")
            #'reforge-forge-github-filter-visibility)
(define-key reforge-forge-github-list-mode-map (kbd "w")
            #'reforge-forge-github-copy-url)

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
