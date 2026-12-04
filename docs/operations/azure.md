---
runbook: azure
agent:
  plan: free          # tf azure plan, read-only
  apply: approval
  bootstrap: never    # service principal and its certificate: Thales only
---

# Azure

One subscription, used for one thing today: the Key Vault key that auto-unseals
OpenBao (plan item 08). Everything except the bootstrap below lives in
`terraform/azure/` and runs through `tf azure` (`docs/operations/terraform.md`).

| What | Where |
|---|---|
| Subscription and tenant ids | `AZURE_SUBSCRIPTION_ID`, `AZURE_TENANT_ID` in zangetsu's `.env` |
| Resource group | `rg-homelab` (`brazilsouth`), created by the bootstrap |
| Terraform identity | service principal `sp-homelab-terraform`, certificate auth |
| Cost guard | budget `homelab-monthly`, US$1, mails the Owner at 50%/100% actual and 100% forecast |

## Bootstrap (once, by hand, from WSL)

Terraform cannot create the identity it signs in with, nor register resource
providers with a principal scoped to one resource group. These steps do that,
from the workstation, never from a host. They need the Azure CLI
(`curl -sL https://aka.ms/InstallAzureCLIDeb | sudo bash`) and an account with
MFA.

Run it as separate blocks, in one shell, and read each result before the next.

```bash
# 1. Type these two lines by hand, with the ids from the portal
#    (Microsoft Entra ID > Overview, Subscriptions).
TENANT=...; SUB_ID=...
```

```bash
# 2. Private temp dir on the WSL filesystem: never inside the repo and never
#    under /mnt/c, where file modes are not enforced and shred cannot work.
cd "$(mktemp -d)"
SUB=/subscriptions/$SUB_ID; RG=$SUB/resourceGroups/rg-homelab
az login --tenant "$TENANT" --use-device-code
az account set --subscription "$SUB_ID"
az account show --query '{name:name, id:id}' -o table
```

```bash
# 3. Resource providers and the resource group.
for p in Microsoft.KeyVault Microsoft.ManagedIdentity Microsoft.HybridCompute Microsoft.HybridConnectivity \
         Microsoft.GuestConfiguration Microsoft.Consumption Microsoft.CostManagement; do
  az provider register --namespace "$p"
done
az group create --name rg-homelab --location brazilsouth -o table
```

```bash
# 4. Service principal with a certificate. The key pair is made here, in the
#    temp dir: only the public certificate goes to Azure, and the private key
#    never leaves this directory until block 5 packs it into the PFX.
openssl req -x509 -newkey rsa:4096 -nodes -days 365 -subj "/CN=sp-homelab-terraform" \
  -keyout sp.key -out sp.crt 2>/dev/null && cat sp.key sp.crt > sp.pem && rm sp.key
PEM=$PWD/sp.pem
APP_ID=$(az ad sp create-for-rbac --name sp-homelab-terraform --cert @sp.crt \
  --role Contributor --scopes "$RG" --query appId -o tsv)
echo "appId: $APP_ID"
az role assignment create --assignee "$APP_ID" --scope "$RG" \
  --role "Role Based Access Control Administrator" -o table
az role assignment create --assignee "$APP_ID" --scope "$SUB" \
  --role "Cost Management Contributor" -o table
```

```bash
# 5. PEM -> password-protected PFX next to zangetsu's .env; the password goes
#    into the .env over stdin and is never printed. Then both files are erased.
#    Chained with &&: if a step fails, nothing is erased and the block can be
#    run again; shred only runs once the PFX and its password are on zangetsu.
PFXPASS=$(openssl rand -base64 24); export PFXPASS
#    hosts/zangetsu/ is not writable by keydrop: the PFX lands in keydrop's home
#    (mode 600 kept by scp) and sudo install moves it into place.
openssl pkcs12 -export -in "$PEM" -out azure-tf.pfx -passout env:PFXPASS &&
chmod 600 azure-tf.pfx &&
scp azure-tf.pfx keydrop@192.168.15.214:azure-tf.pfx &&
ssh -t keydrop@192.168.15.214 'sudo install -m 600 -o keydrop -g keydrop ~/azure-tf.pfx /opt/homelab/hosts/zangetsu/azure-tf.pfx && shred -u ~/azure-tf.pfx' &&
printf '%s' "$PFXPASS" | ssh keydrop@192.168.15.214 \
  'read -r p; printf "AZURE_TF_CERT_PASSWORD=%s\n" "$p" >> /opt/homelab/hosts/zangetsu/.env' &&
shred -u "$PEM" sp.crt azure-tf.pfx && echo "PFX on zangetsu, local copies erased"
unset PFXPASS
```

Then fill `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` and `AZURE_TF_CLIENT_ID`
(the appId) in zangetsu's `.env`, keeping `AZURE_TF_CERT_PATH` as in
`.env.example`. The PFX is gitignored (`*.pfx`) and backed up with `/opt`.

## Permissions of the Terraform identity

| Role | Scope | Why |
|---|---|---|
| Contributor | `rg-homelab` | create the Key Vault, its key and the rest |
| Role Based Access Control Administrator | `rg-homelab` | grant OpenBao's identity the Key Vault crypto role |
| Cost Management Contributor | subscription | the budget |

Nothing at subscription scope can create resources. Once the Key Vault role is
known (item 08, phase 2), the RBAC Administrator assignment gets a condition
that allows granting only that role.

## Certificate rotation

The certificate lasts one year. Before it expires, make a new key pair as in
block 4 and add its certificate next to the old one:

```bash
az ad sp credential reset --id "$APP_ID" --cert @sp.crt --append
```

then repeat block 5 and remove the old credential with
`az ad sp credential delete --id "$APP_ID" --key-id <old key id>`.
