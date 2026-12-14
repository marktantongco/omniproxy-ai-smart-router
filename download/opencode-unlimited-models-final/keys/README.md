# keys/

Deployment keys live here. **Nothing private is committed** — see `.gitignore`.

| File | Committed? | Purpose |
|---|---|---|
| `oracle_free_id_ed25519.pub` | YES (public) | SSH public key injected into the Oracle A1.Flex VM at Stage A launch |
| `oracle_free_id_ed25519` | **NO — local only** | SSH private key for the same VM (`chmod 600`; keep out of any git remote). Stored bare-named under the operator's `keys-local/` — survived two sandbox recycles (OR17/OR18 evidence: the purge layer removes `*.pem` files, not bare-named OpenSSH keys) |
| *(no `admin_key.pem` anywhere)* | — | The OCI API signing private half is **never stored as `.pem`** — the persistence layer purges `*.pem` under the persistent tree at restore time (OR18, learned 2026-12-11 the hard way: three generations of the key lost). It lives base64-wrapped at the operator's `keys-local/oci-sign-rsa.b64` (0600) and is decoded into tmpfs by the Stage A retry script at run time. Dead fingerprints to delete from the console: `b1:44:df:25:…`, `be:75:09:9f:…:43:c4`, `4e:bc:e2:b1:…:f3:fe` |
| `admin_key.pub` | YES (public) | Public half of the current signing key — upload this exact file to **OCI Console → Identity → Users → API Keys → Add API Key**. Registration fingerprint (MD5 of DER): `81:41:1d:4a:ca:ae:f8:6e:ae:f6:ee:dc:50:29:c3:6d` — set `OCI_CLI_FINGERPRINT` to this value for Stage A |

Generate your own pair if you prefer:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/oracle_free_id_ed25519 -C "oracle-free-oc-proxy"
SSH_PUBKEY_FILE=~/.ssh/oracle_free_id_ed25519.pub bash oc-proxy/deploy-oc-proxy-oci-stage-a.sh
```
