# Route Google Cloud service announcements (product changes, security,
# suspension, billing, etc.) to a shared team list instead of individual
# accounts. See https://github.com/cal-itp/data-infra/issues/5719
resource "google_project_service" "essentialcontacts" {
  project            = google_project.tfer--cal-itp-data-infra-staging.project_id
  service            = "essentialcontacts.googleapis.com"
  disable_on_destroy = false
}

resource "google_essential_contacts_contact" "infrastructure_team" {
  parent                              = "projects/${google_project.tfer--cal-itp-data-infra-staging.project_id}"
  email                               = "airflow-alerts-infrastructure@dot.ca.gov"
  language_tag                        = "en-US"
  notification_category_subscriptions = ["ALL"]

  depends_on = [google_project_service.essentialcontacts]
}
