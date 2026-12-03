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

```bash
TENANT=<tenant id>; SUB_ID=<subscription id>
SUB=/subscriptions/$SUB_ID; RG=$SUB/resourceGroups/rg-homelab

az login --tenant "$TENANT"
az account set --subscription "$SUB_ID"

for p in Microsoft.KeyVault Microsoft.HybridCompute Microsoft.HybridConnectivity \
         Microsoft.GuestConfiguration Microsoft.Consumption Microsoft.CostManagement; do
  az provider register --namespace "$p"
done
az group create --name rg-homelab --location brazilsouth

# Prints appId and the path of a PEM with the certificate and its private key.
az ad sp create-for-rbac --name sp-homelab-terraform --create-cert --years 1 \
  --role Contributor --scopes "$RG" --query '{appId:appId, pem:fileWithCertAndPrivateKey}'
APP_ID=<appId>; PEM=<pem>

az role assignment create --assignee "$APP_ID" --scope "$RG" \
  --role "Role Based Access Control Administrator"
az role assignment create --assignee "$APP_ID" --scope "$SUB" \
  --role "Cost Management Contributor"

# PEM -> password-protected PFX, copied next to zangetsu's .env; the password
# goes into the .env over stdin and is never printed.
PFXPASS=$(openssl rand -base64 24); export PFXPASS
openssl pkcs12 -export -in "$PEM" -out azure-tf.pfx -passout env:PFXPASS
scp azure-tf.pfx keydrop@192.168.15.214:/opt/homelab/hosts/zangetsu/azure-tf.pfx
ssh keydrop@192.168.15.214 'chmod 600 /opt/homelab/hosts/zangetsu/azure-tf.pfx'
printf '%s' "$PFXPASS" | ssh keydrop@192.168.15.214 \
  'read -r p; printf "AZURE_TF_CERT_PASSWORD=%s\n" "$p" >> /opt/homelab/hosts/zangetsu/.env'
shred -u "$PEM" azure-tf.pfx; unset PFXPASS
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

The certificate lasts one year. Before it expires:

```bash
az ad sp credential reset --id "$APP_ID" --create-cert --years 1 --append
```

then repeat the PFX steps above and remove the old credential with
`az ad sp credential delete --id "$APP_ID" --key-id <old key id>`.
