resource "google_compute_ssl_policy" "metabase-staging" {
  name            = "metabase-staging"
  profile         = "MODERN"
  min_tls_version = "TLS_1_2"
}
