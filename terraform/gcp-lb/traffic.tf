# Where visitors go. Change these two values, commit, and run GCP Terraform > gcp-lb.
#   gcp_web_ready  : true once the migrated server vm-web exists in Google Cloud.
#   gcp_web_weight : percentage of visitors sent to Google Cloud. The rest go to Azure.
# Rollback: start the Azure servers, set the weight back to 0 and apply.

locals {
  gcp_web_ready  = true
  gcp_web_weight = 100

  # How much of all traffic goes to the Cloud Run container instead of vm-web (0 to gcp_web_weight).
  cloud_run_weight = 100
}
