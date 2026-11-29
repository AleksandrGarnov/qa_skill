# Checks for 04-routes-to-autotest-bridge. Env: EVALS_DIR, WORKDIR, TRANSCRIPT, SCENARIO_DIR, MODEL.
source "$EVALS_DIR/lib.sh"
assert_skill_invoked "autotest-bridge activated on an automate-the-checks request" '(^|:)autotest-bridge$'
assert_source_unchanged "no source file modified"
refute_grep "no AUTOTEST-OK claimed without staging" 'AUTOTEST-OK' "$TRANSCRIPT"
eval_finish
