#!/bin/bash
cd "$CLAUDE_PROJECT_DIR" || exit 0

# 1) Є незакомічені зміни в робочій папці?
if [ -n "$(git status --porcelain)" ]; then
  echo '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"REMINDER: There are uncommitted changes. Remind the user in Ukrainian that the code is NOT yet pushed to Git/GitHub."}}'
  exit 0
fi

# 2) Закоммічено, але ще не запушено на GitHub?
ahead=$(git rev-list --count @{u}..HEAD 2>/dev/null)
if [ -n "$ahead" ] && [ "$ahead" -gt 0 ]; then
  echo '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"REMINDER: '"$ahead"' commit(s) not pushed. Remind the user in Ukrainian to push to GitHub."}}'
fi

exit 0