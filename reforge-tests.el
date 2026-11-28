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

;; (provide 'reforge-tests)

;;; reforge-tests.el ends here
