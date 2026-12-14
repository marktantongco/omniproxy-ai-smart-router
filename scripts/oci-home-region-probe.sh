#!/usr/bin/env bash
# oci-home-region-probe.sh — find the tenancy's home region by probing IAM
# endpoints. IAM API calls are only valid against the home region; wrong-region
# calls return 401 NotAuthenticated even with perfectly valid signatures.
# The one region that returns the user OCID (HTTP 200) IS the home region.
set -u
. /home/z/my-project/keys-local/oci-auth.env
export OCI_CLI_KEY_FILE="${OCI_CLI_KEY_FILE:-/dev/shm/oci-sign-rsa-1001.pem}"
export SUPPRESS_LABEL_WARNING=True

REGIONS="ap-singapore-1 ap-tokyo-1 ap-osaka-1 ap-seoul-1 ap-chuncheon-1 ap-chiyoda-1 \
ap-mumbai-1 ap-hyderabad-1 ap-delhi-1 ap-sydney-1 ap-melbourne-1 \
us-ashburn-1 us-phoenix-1 us-chicago-1 us-sanjose-1 ca-toronto-1 ca-montreal-1 \
sa-saopaulo-1 sa-santiago-1 sa-valparaiso-1 sa-vinhedo-1 \
eu-frankfurt-1 eu-amsterdam-1 eu-paris-1 eu-marseille-1 eu-milan-1 eu-stockholm-1 \
eu-madrid-1 eu-cracow-1 uk-london-1 uk-cardiff-1 af-johannesburg-1 \
me-jeddah-1 me-dubai-1 me-abudhabi-1 il-jerusalem-1 mx-queretaro-1 mx-monterrey-1"

echo "probing $(echo $REGIONS | wc -w) regions with a signed IAM call..."
for R in $REGIONS; do
  OUT=$(oci iam user get --user-id "$OCI_CLI_USER" --region "$R" \
    --query 'data.id' --raw-output 2>&1)
  if printf '%s' "$OUT" | grep -q "ocid1.user"; then
    echo "MATCH  $R -> $OUT"
  elif printf '%s' "$OUT" | grep -q "NotAuthenticated"; then
    echo "401    $R"
  else
    echo "ERR    $R -> $(printf '%s' "$OUT" | grep -oE '"code": "[^"]+"' | head -1)"
  fi
done
echo "probe done"
