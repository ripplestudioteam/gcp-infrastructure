# Remote state lives in a private, versioned GCS bucket (created by hand during
# bootstrap — see the README). The bucket name is supplied at init time via
# -backend-config so it is not hard-coded here:
#
#   terraform init -backend-config="bucket=YOUR_STATE_BUCKET"
#
# State for this stack contains generated passwords and the assembled
# DATABASE_URL in plaintext, which is why the bucket must be private and
# versioned.
terraform {
  backend "gcs" {
    prefix = "bookings-api/prod"
  }
}
