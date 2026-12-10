#!/usr/bin/env bash
# Usage: try-role.sh <role-arn> <expect: allow|deny> [s3-key]
# Requests this job's OIDC token and calls AssumeRoleWithWebIdentity with it.
# Prints only the outcome; never the token or credentials.
set -uo pipefail
role="$1"; expect="$2"; key="${3:-}"
tok=$(curl -sS -H "Authorization: bearer $ACTIONS_ID_TOKEN_REQUEST_TOKEN" \
  "$ACTIONS_ID_TOKEN_REQUEST_URL&audience=sts.amazonaws.com" | jq -r .value)
if [ -z "$tok" ] || [ "$tok" = "null" ]; then echo "RESULT role=$role expect=$expect got=no-token"; exit 1; fi
sub=$(python3 -c 'import sys,json,base64; p=sys.argv[1].split(".")[1]; p+="="*(-len(p)%4); print(json.loads(base64.urlsafe_b64decode(p))["sub"])' "$tok")
echo "token subject: $sub"
out=$(aws sts assume-role-with-web-identity --role-arn "$role" --role-session-name "gh-${GITHUB_RUN_ID}-${GITHUB_JOB}" \
  --web-identity-token "$tok" --duration-seconds 900 --output json 2>&1); rc=$?
unset tok
if [ $rc -ne 0 ]; then
  echo "RESULT role=$role expect=$expect got=deny: $(grep -o 'An error occurred ([A-Za-z]*)' <<<"$out")"
  [ "$expect" = deny ]; exit $?
fi
export AWS_ACCESS_KEY_ID=$(jq -r .Credentials.AccessKeyId <<<"$out") AWS_SECRET_ACCESS_KEY=$(jq -r .Credentials.SecretAccessKey <<<"$out") AWS_SESSION_TOKEN=$(jq -r .Credentials.SessionToken <<<"$out")
echo "RESULT role=$role expect=$expect got=allow as $(jq -r .AssumedRoleUser.Arn <<<"$out")"
unset out
aws sts get-caller-identity --query Arn --output text
if [ -n "$key" ]; then echo "run ${GITHUB_RUN_ID} attempt ${GITHUB_RUN_ATTEMPT} by ${GITHUB_TRIGGERING_ACTOR}" | aws s3 cp - "s3://lz-test-probe-703655428246/$key" --only-show-errors && echo "wrote $key"; fi
[ "$expect" = allow ]
