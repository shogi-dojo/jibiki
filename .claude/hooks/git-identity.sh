#!/bin/sh
# Cloud sessions commit as "Claude <noreply@anthropic.com>". Use the maintainer's identity
# in this repository instead. It must be set before the first commit: the docs/*.tsv ledgers
# record commit SHAs, so fixing authors later breaks them. Other identities and forks are kept.
# Runs at session start and from scripts/author_cycle.rb.
cd "${CLAUDE_PROJECT_DIR:-.}" || exit 0
case "$(git var GIT_AUTHOR_IDENT 2>/dev/null) $(git var GIT_COMMITTER_IDENT 2>/dev/null)" in *@anthropic.com*) ;; *) exit 0 ;; esac
case "$(git remote get-url origin 2>/dev/null)" in *shogi-dojo/jibiki|*shogi-dojo/jibiki.git|*shogi-dojo/jibiki/) ;; *) exit 0 ;; esac
git config user.name "Ihor"
git config user.email "play@shogi-dojo.com"
