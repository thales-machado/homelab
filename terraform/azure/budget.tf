# Cost guard: the subscription should cost cents (Key Vault software key for the
# OpenBao unseal). Mails go to the subscription Owner role, so no address lives
# in the repo.
resource "azurerm_consumption_budget_subscription" "homelab" {
  name            = "homelab-monthly"
  subscription_id = data.azurerm_subscription.current.id
  amount          = 1
  time_grain      = "Monthly"

  time_period {
    start_date = "2026-12-01T00:00:00Z"
  }

  notification {
    operator       = "GreaterThanOrEqualTo"
    threshold      = 50
    threshold_type = "Actual"
    contact_roles  = ["Owner"]
  }

  notification {
    operator       = "GreaterThanOrEqualTo"
    threshold      = 100
    threshold_type = "Actual"
    contact_roles  = ["Owner"]
  }

  notification {
    operator       = "GreaterThanOrEqualTo"
    threshold      = 100
    threshold_type = "Forecasted"
    contact_roles  = ["Owner"]
  }
}
